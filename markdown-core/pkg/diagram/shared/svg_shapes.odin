// Port of src/svg/shapes.ts.
package diagram_shared

import "core:math"
import "core:strings"
import layout "../layout"

Shape_Size :: struct {
	w:  f64,
	h:  f64,
	// Vertical shift of the label from the shape's center.
	dy: f64,
}

PAD_X :: 18
PAD_Y :: 12

@(private = "file")
Sizer :: #type proc(tw, th: f64) -> Shape_Size
@(private = "file")
Drawer :: #type proc(w, h: f64, a: string, line: string) -> string

// Distance from the bounding box to the outline on a side: 0 top, 1 right, 2 bottom, 3 left.
// `t` is how far along the side from its middle, to the right or down.
@(private = "file")
Inset :: #type proc(w, h: f64, side: int, t: f64) -> f64

// How much of a side edges may spread along, centered on its middle: the top and bottom, or the
// left and right when `sideways`. A shape without one keeps its edges at the middle.
@(private = "file")
Edge_Span :: #type proc(w, h: f64, sideways: bool) -> f64

@(private = "file")
Shape_Def :: struct {
	size:     Sizer,
	draw:     Drawer,
	inset:    Inset,
	span:     Edge_Span,
	no_label: bool,
	// Ignores style fills.
	bare:     bool,
}

// Kept clear at each end of a straight side, for the corner.
@(private = "file")
CORNER :: 12

@(private = "file")
flat :: proc(w, h: f64, sideways: bool) -> f64 {
	return (sideways ? h : w) - 2 * CORNER
}

// Straight along the top and bottom except for `cut(h)` at each end, and not straight at the sides.
// The upstream makes these with `flatAcross(cut)`; the port has one for each cut.
@(private = "file")
flat_across_none :: proc(w, h: f64, sideways: bool) -> f64 {
	return sideways ? 0 : w - 2 * 0 - 2 * CORNER
}

@(private = "file")
flat_across_quarter :: proc(w, h: f64, sideways: bool) -> f64 {
	return sideways ? 0 : w - 2 * (h / 4) - 2 * CORNER
}

// How far an ellipse's outline has fallen away from its bounding box, `t` from the middle of a side `half` long.
@(private = "file")
bulge :: proc(t: f64, half: f64, depth: f64) -> f64 {
	k := layout.js_min(1, abs(t) / half)
	return depth * (1 - math.sqrt(1 - k * k))
}

@(private = "file")
round_inset :: proc(w, h: f64, side: int, t: f64) -> f64 {
	return side & 1 != 0 ? bulge(t, h / 2, w / 2) : bulge(t, w / 2, h / 2)
}

@(private = "file")
round_span :: proc(w, h: f64, sideways: bool) -> f64 {
	return (sideways ? h : w) * 0.6
}

@(private = "file")
cap_inset :: proc(w, _h: f64, side: int, t: f64) -> f64 {
	return side & 1 != 0 ? 0 : bulge(t, w / 2, layout.js_min(12, layout.js_max(6, w / 14)))
}

// The upstream makes these with `fixed(w, h)`; the port has one for each size.
@(private = "file")
fixed_14 :: proc(_, _: f64) -> Shape_Size {return {14, 14, 0}}
@(private = "file")
fixed_18 :: proc(_, _: f64) -> Shape_Size {return {18, 18, 0}}
@(private = "file")
fixed_72_8 :: proc(_, _: f64) -> Shape_Size {return {72, 8, 0}}
@(private = "file")
fixed_32_40 :: proc(_, _: f64) -> Shape_Size {return {32, 40, 0}}
@(private = "file")
fixed_44 :: proc(_, _: f64) -> Shape_Size {return {44, 44, 0}}
@(private = "file")
fixed_36_56 :: proc(_, _: f64) -> Shape_Size {return {36, 56, 0}}

@(private = "file")
tri_size :: proc(tw, th: f64, flip: bool) -> Shape_Size {
	w := layout.js_max(1.6 * tw + 40, 80)
	h := (th + 10) / (1 - (tw + 8) / w)
	dy := h / 2 - 10 - th / 2
	return {w, h, flip ? -dy : dy}
}

@(private = "file")
path :: proc(d: string, a: string) -> string {
	return strings.concatenate({`<path d="`, d, `"`, a, "/>"})
}

@(private = "file")
lean_inset :: proc(_w, h: f64, side: int, _t: f64) -> f64 {
	return side & 1 != 0 ? h / 8 : 0
}

@(private = "file")
box :: proc(tw, th: f64) -> Shape_Size {
	return {layout.js_max(tw + 2 * PAD_X, 2 * PAD_X + 12), th + 2 * PAD_Y, 0}
}

@(private = "file")
poly :: proc(points: []f64, a: string) -> string {
	d := strings.builder_make()
	for i := 0; i < len(points); i += 2 {
		if i > 0 {
			strings.write_byte(&d, ' ')
		}
		strings.write_string(&d, num(points[i]))
		strings.write_byte(&d, ',')
		strings.write_string(&d, num(points[i + 1]))
	}
	return strings.concatenate({`<polygon points="`, strings.to_string(d), `"`, a, "/>"})
}

@(private = "file")
rect :: proc(w, h: f64, a: string, rx := "") -> string {
	return strings.concatenate(
		{`<rect x="`, num(-w / 2), `" y="`, num(-h / 2), `" width="`, num(w), `" height="`, num(h), `"`, rx, a, "/>"},
	)
}

// The shapes, in the upstream's order.
Shape_Kind :: enum u8 {
	Rect,
	Rounded,
	Stadium,
	Fr_Rect,
	Cyl,
	Circle,
	Dbl_Circ,
	Ellipse,
	Diam,
	Hex,
	Odd,
	Lean_R,
	Lean_L,
	Trap_B,
	Trap_T,
	Text,
	Sm_Circ,
	F_Circ,
	Fr_Circ,
	Fork,
	Notch_Rect,
	Lin_Rect,
	Div_Rect,
	Win_Pane,
	Tri,
	Flip_Tri,
	Sl_Rect,
	Notch_Pent,
	Hourglass,
	Delay,
	H_Cyl,
	Cross_Circ,
	St_Rect,
	Doc,
	Flag,
	Datastore,
	Folder,
	Bucket,
	Console,
	Browser,
	Person,
	Bang,
	Cloud,
	Brace,
	Brace_R,
	Braces,
	Bolt,
	Lin_Cyl,
	Curv_Trap,
	Docs,
	Bow_Rect,
	Tag_Rect,
	Tag_Doc,
	Lin_Doc,
	Collapsed_Group,
}

// The name of each shape, as a diagram names it.
SHAPE_NAMES := [Shape_Kind]string {
	.Rect            = "rect",
	.Rounded         = "rounded",
	.Stadium         = "stadium",
	.Fr_Rect         = "fr-rect",
	.Cyl             = "cyl",
	.Circle          = "circle",
	.Dbl_Circ        = "dbl-circ",
	.Ellipse         = "ellipse",
	.Diam            = "diam",
	.Hex             = "hex",
	.Odd             = "odd",
	.Lean_R          = "lean-r",
	.Lean_L          = "lean-l",
	.Trap_B          = "trap-b",
	.Trap_T          = "trap-t",
	.Text            = "text",
	.Sm_Circ         = "sm-circ",
	.F_Circ          = "f-circ",
	.Fr_Circ         = "fr-circ",
	.Fork            = "fork",
	.Notch_Rect      = "notch-rect",
	.Lin_Rect        = "lin-rect",
	.Div_Rect        = "div-rect",
	.Win_Pane        = "win-pane",
	.Tri             = "tri",
	.Flip_Tri        = "flip-tri",
	.Sl_Rect         = "sl-rect",
	.Notch_Pent      = "notch-pent",
	.Hourglass       = "hourglass",
	.Delay           = "delay",
	.H_Cyl           = "h-cyl",
	.Cross_Circ      = "cross-circ",
	.St_Rect         = "st-rect",
	.Doc             = "doc",
	.Flag            = "flag",
	.Datastore       = "datastore",
	.Folder          = "folder",
	.Bucket          = "bucket",
	.Console         = "console",
	.Browser         = "browser",
	.Person          = "person",
	.Bang            = "bang",
	.Cloud           = "cloud",
	.Brace           = "brace",
	.Brace_R         = "brace-r",
	.Braces          = "braces",
	.Bolt            = "bolt",
	.Lin_Cyl         = "lin-cyl",
	.Curv_Trap       = "curv-trap",
	.Docs            = "docs",
	.Bow_Rect        = "bow-rect",
	.Tag_Rect        = "tag-rect",
	.Tag_Doc         = "tag-doc",
	.Lin_Doc         = "lin-doc",
	.Collapsed_Group = "collapsedGroup",
}

@(private = "file")
SHAPES := [Shape_Kind]Shape_Def {
	.Rect = {size = box, span = flat, draw = proc(w, h: f64, a, _: string) -> string {return rect(w, h, rounded(a))}},
	.Rounded = {
		size = box,
		span = flat,
		draw = proc(w, h: f64, a, _: string) -> string {
			return rect(w, h, a, strings.concatenate({` rx="`, num(layout.js_min(12, h / 2)), `"`}))
		},
	},
	.Stadium = {
		inset = proc(_w, h: f64, side: int, t: f64) -> f64 {return side & 1 != 0 ? bulge(t, h / 2, h / 2) : 0},
		span = proc(w, h: f64, sideways: bool) -> f64 {return sideways ? h * 0.6 : w - h},
		size = proc(tw, th: f64) -> Shape_Size {
			h := th + 2 * PAD_Y
			return {tw + h * 0.5 + 2 * PAD_X - 8, h, 0}
		},
		draw = proc(w, h: f64, a, _: string) -> string {return rect(w, h, a, strings.concatenate({` rx="`, num(h / 2), `"`}))},
	},
	.Fr_Rect = {
		span = flat,
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 16, th + 2 * PAD_Y, 0}},
		draw = proc(w, h: f64, a, line: string) -> string {
			x := w / 2 - 8
			return strings.concatenate(
				{
					rect(w, h, rounded(a)),
					`<path d="M`,
					num(-x),
					",",
					num(-h / 2),
					"V",
					num(h / 2),
					"M",
					num(x),
					",",
					num(-h / 2),
					"V",
					num(h / 2),
					`" fill="none"`,
					line,
					"/>",
				},
			)
		},
	},
	.Cyl = {
		inset = cap_inset,
		span = proc(w, h: f64, sideways: bool) -> f64 {return sideways ? h - 2 * CORNER - 12 : w * 0.6},
		size = proc(tw, th: f64) -> Shape_Size {
			w := layout.js_max(tw + 2 * PAD_X, 56)
			ry := layout.js_min(12, layout.js_max(6, w / 14))
			return {w, th + 2 * PAD_Y + 2 * ry, ry / 2}
		},
		draw = proc(w, h: f64, a, line: string) -> string {
			rx := w / 2
			ry := layout.js_min(12, layout.js_max(6, w / 14))
			top := -h / 2 + ry
			bottom := h / 2 - ry
			return strings.concatenate(
				{
					`<path d="M`,
					num(-rx),
					",",
					num(top),
					"A",
					num(rx),
					",",
					num(ry),
					" 0 0 1 ",
					num(rx),
					",",
					num(top),
					"V",
					num(bottom),
					"A",
					num(rx),
					",",
					num(ry),
					" 0 0 1 ",
					num(-rx),
					",",
					num(bottom),
					`Z"`,
					a,
					"/>",
					`<path d="M`,
					num(-rx),
					",",
					num(top),
					"A",
					num(rx),
					",",
					num(ry),
					" 0 0 0 ",
					num(rx),
					",",
					num(top),
					`" fill="none"`,
					line,
					"/>",
				},
			)
		},
	},
	.Circle = {
		inset = round_inset,
		span = round_span,
		size = proc(tw, th: f64) -> Shape_Size {
			d := layout.js_max(math.sqrt(tw * tw + th * th) + 16, 44)
			return {d, d, 0}
		},
		draw = proc(w, _h: f64, a, _: string) -> string {return strings.concatenate({`<circle r="`, num(w / 2), `"`, a, "/>"})},
	},
	.Dbl_Circ = {
		inset = round_inset,
		span = round_span,
		size = proc(tw, th: f64) -> Shape_Size {
			d := layout.js_max(math.sqrt(tw * tw + th * th) + 26, 54)
			return {d, d, 0}
		},
		draw = proc(w, _h: f64, a, line: string) -> string {
			return strings.concatenate({`<circle r="`, num(w / 2), `"`, a, `/><circle r="`, num(w / 2 - 5), `" fill="none"`, line, "/>"})
		},
	},
	.Ellipse = {
		inset = round_inset,
		span = round_span,
		size = proc(tw, th: f64) -> Shape_Size {return {tw * 1.3 + 2 * PAD_X, th * 1.2 + 2 * PAD_Y, 0}},
		draw = proc(w, h: f64, a, _: string) -> string {
			return strings.concatenate({`<ellipse rx="`, num(w / 2), `" ry="`, num(h / 2), `"`, a, "/>"})
		},
	},
	.Diam = {
		inset = proc(w, h: f64, side: int, t: f64) -> f64 {return side & 1 != 0 ? (abs(t) * w) / h : (abs(t) * h) / w},
		span = proc(w, h: f64, sideways: bool) -> f64 {return (sideways ? h : w) * 0.6},
		size = proc(tw, th: f64) -> Shape_Size {
			a := tw + 16
			b := th + 8
			return {a + 1.6 * b, a / 1.6 + b, 0}
		},
		draw = proc(w, h: f64, a, _: string) -> string {return poly({0, -h / 2, w / 2, 0, 0, h / 2, -w / 2, 0}, a)},
	},
	.Hex = {
		inset = proc(_w, _h: f64, side: int, t: f64) -> f64 {return side & 1 != 0 ? abs(t) / 2 : 0},
		span = proc(w, h: f64, sideways: bool) -> f64 {return sideways ? h * 0.5 : w - h / 2 - CORNER},
		size = proc(tw, th: f64) -> Shape_Size {
			h := th + 2 * PAD_Y
			return {tw + 2 * PAD_X + h / 2, h, 0}
		},
		draw = proc(w, h: f64, a, _: string) -> string {
			m := h / 4
			return poly({-w / 2 + m, -h / 2, w / 2 - m, -h / 2, w / 2, 0, w / 2 - m, h / 2, -w / 2 + m, h / 2, -w / 2, 0}, a)
		},
	},
	.Odd = {
		inset = proc(_w, h: f64, side: int, _t: f64) -> f64 {return side == 3 ? h / 4 : 0},
		span = flat_across_none,
		size = proc(tw, th: f64) -> Shape_Size {
			h := th + 2 * PAD_Y
			return {tw + 2 * PAD_X + h / 4, h, 0}
		},
		draw = proc(w, h: f64, a, _: string) -> string {
			notch := h / 4
			return poly({-w / 2, -h / 2, w / 2, -h / 2, w / 2, h / 2, -w / 2, h / 2, -w / 2 + notch, 0}, a)
		},
	},
	.Lean_R = {
		inset = lean_inset,
		span = flat_across_quarter,
		size = proc(tw, th: f64) -> Shape_Size {
			h := th + 2 * PAD_Y
			return {tw + 2 * PAD_X + h / 2, h, 0}
		},
		draw = proc(w, h: f64, a, _: string) -> string {
			s := h / 4
			return poly({-w / 2 + s, -h / 2, w / 2, -h / 2, w / 2 - s, h / 2, -w / 2, h / 2}, a)
		},
	},
	.Lean_L = {
		inset = lean_inset,
		span = flat_across_quarter,
		size = proc(tw, th: f64) -> Shape_Size {
			h := th + 2 * PAD_Y
			return {tw + 2 * PAD_X + h / 2, h, 0}
		},
		draw = proc(w, h: f64, a, _: string) -> string {
			s := h / 4
			return poly({-w / 2, -h / 2, w / 2 - s, -h / 2, w / 2, h / 2, -w / 2 + s, h / 2}, a)
		},
	},
	.Trap_B = {
		inset = lean_inset,
		span = flat_across_quarter,
		size = proc(tw, th: f64) -> Shape_Size {
			h := th + 2 * PAD_Y
			return {tw + 2 * PAD_X + h / 2, h, 0}
		},
		draw = proc(w, h: f64, a, _: string) -> string {
			s := h / 4
			return poly({-w / 2 + s, -h / 2, w / 2 - s, -h / 2, w / 2, h / 2, -w / 2, h / 2}, a)
		},
	},
	.Trap_T = {
		inset = lean_inset,
		span = flat_across_quarter,
		size = proc(tw, th: f64) -> Shape_Size {
			h := th + 2 * PAD_Y
			return {tw + 2 * PAD_X + h / 2, h, 0}
		},
		draw = proc(w, h: f64, a, _: string) -> string {
			s := h / 4
			return poly({-w / 2, -h / 2, w / 2, -h / 2, w / 2 - s, h / 2, -w / 2 + s, h / 2}, a)
		},
	},
	.Text = {
		bare = true,
		span = flat,
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 8, th + 8, 0}},
		draw = proc(w, h: f64, _, _: string) -> string {return rect(w, h, ` fill="none" stroke="none"`)},
	},
	.Sm_Circ = {
		no_label = true,
		inset = round_inset,
		span = round_span,
		size = fixed_14,
		draw = proc(w, _h: f64, a, _: string) -> string {return strings.concatenate({`<circle r="`, num(w / 2), `"`, a, "/>"})},
	},
	.F_Circ = {
		no_label = true,
		inset = round_inset,
		span = round_span,
		size = fixed_14,
		draw = proc(w, _h: f64, _a, line: string) -> string {
			return strings.concatenate({`<circle r="`, num(w / 2), `" fill="var(--_l)"`, line, "/>"})
		},
	},
	.Fr_Circ = {
		no_label = true,
		inset = round_inset,
		span = round_span,
		size = fixed_18,
		draw = proc(w, _h: f64, a, line: string) -> string {
			return strings.concatenate({`<circle r="`, num(w / 2), `"`, a, `/><circle r="`, num(w / 2 - 4), `" fill="var(--_l)"`, line, "/>"})
		},
	},
	.Fork = {
		no_label = true,
		span = proc(w, h: f64, sideways: bool) -> f64 {return (sideways ? h : w) - 8},
		size = fixed_72_8,
		draw = proc(w, h: f64, _a, line: string) -> string {
			return rect(w, h, strings.concatenate({` fill="var(--_l)"`, line}), ` rx="2"`)
		},
	},
	.Notch_Rect = {
		size = box,
		span = flat,
		draw = proc(w, h: f64, a, _: string) -> string {
			c: f64 = 10
			return poly({-w / 2 + c, -h / 2, w / 2, -h / 2, w / 2, h / 2, -w / 2, h / 2, -w / 2, -h / 2 + c}, a)
		},
	},
	.Lin_Rect = {
		span = flat,
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 8, th + 2 * PAD_Y, 0}},
		draw = proc(w, h: f64, a, line: string) -> string {
			return strings.concatenate(
				{rect(w, h, rounded(a)), `<path d="M`, num(-w / 2 + 8), ",", num(-h / 2), "V", num(h / 2), `" fill="none"`, line, "/>"},
			)
		},
	},
	.Div_Rect = {
		span = flat,
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X, th + 2 * PAD_Y + 8, 4}},
		draw = proc(w, h: f64, a, line: string) -> string {
			return strings.concatenate(
				{rect(w, h, rounded(a)), `<path d="M`, num(-w / 2), ",", num(-h / 2 + 8), "H", num(w / 2), `" fill="none"`, line, "/>"},
			)
		},
	},
	.Win_Pane = {
		span = flat,
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 8, th + 2 * PAD_Y + 8, 4}},
		draw = proc(w, h: f64, a, line: string) -> string {
			return strings.concatenate(
				{
					rect(w, h, rounded(a)),
					`<path d="M`,
					num(-w / 2 + 8),
					",",
					num(-h / 2),
					"V",
					num(h / 2),
					"M",
					num(-w / 2),
					",",
					num(-h / 2 + 8),
					"H",
					num(w / 2),
					`" fill="none"`,
					line,
					"/>",
				},
			)
		},
	},
	.Tri = {
		inset = proc(w, _h: f64, side: int, _t: f64) -> f64 {return side & 1 != 0 ? w / 4 : 0},
		size = proc(tw, th: f64) -> Shape_Size {return tri_size(tw, th, false)},
		draw = proc(w, h: f64, a, _: string) -> string {return poly({0, -h / 2, w / 2, h / 2, -w / 2, h / 2}, a)},
	},
	.Flip_Tri = {
		inset = proc(w, _h: f64, side: int, _t: f64) -> f64 {return side & 1 != 0 ? w / 4 : 0},
		size = proc(tw, th: f64) -> Shape_Size {return tri_size(tw, th, true)},
		draw = proc(w, h: f64, a, _: string) -> string {return poly({-w / 2, -h / 2, w / 2, -h / 2, 0, h / 2}, a)},
	},
	.Sl_Rect = {
		inset = proc(_w, _h: f64, side: int, _t: f64) -> f64 {return side == 0 ? 5 : 0},
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X, th + 2 * PAD_Y + 10, 5}},
		draw = proc(w, h: f64, a, _: string) -> string {return poly({-w / 2, -h / 2 + 10, w / 2, -h / 2, w / 2, h / 2, -w / 2, h / 2}, a)},
	},
	.Notch_Pent = {
		span = flat,
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X, th + 2 * PAD_Y, 0}},
		draw = proc(w, h: f64, a, _: string) -> string {
			c: f64 = 10
			return poly({-w / 2 + c, -h / 2, w / 2 - c, -h / 2, w / 2, -h / 2 + c, w / 2, h / 2, -w / 2, h / 2, -w / 2, -h / 2 + c}, a)
		},
	},
	.Hourglass = {
		no_label = true,
		inset = proc(w, _h: f64, side: int, _t: f64) -> f64 {return side & 1 != 0 ? w / 2 : 0},
		size = fixed_32_40,
		draw = proc(w, h: f64, a, _: string) -> string {return poly({-w / 2, -h / 2, w / 2, -h / 2, -w / 2, h / 2, w / 2, h / 2}, a)},
	},
	.Delay = {
		size = proc(tw, th: f64) -> Shape_Size {
			h := th + 2 * PAD_Y
			return {tw + 2 * PAD_X + h / 4, h, 0}
		},
		draw = proc(w, h: f64, a, _: string) -> string {
			r := h / 2
			return strings.concatenate(
				{
					`<path d="M`,
					num(-w / 2),
					",",
					num(-r),
					"H",
					num(w / 2 - r),
					"A",
					num(r),
					",",
					num(r),
					" 0 0 1 ",
					num(w / 2 - r),
					",",
					num(r),
					"H",
					num(-w / 2),
					`Z"`,
					a,
					"/>",
				},
			)
		},
	},
	.H_Cyl = {
		size = proc(tw, th: f64) -> Shape_Size {
			h := th + 2 * PAD_Y
			rx := layout.js_min(12, h / 4)
			return {tw + 2 * PAD_X + 2 * rx, h, 0}
		},
		draw = proc(w, h: f64, a, line: string) -> string {
			ry := h / 2
			rx := layout.js_min(12, h / 4)
			l := -w / 2 + rx
			r := w / 2 - rx
			return strings.concatenate(
				{
					`<path d="M`,
					num(l),
					",",
					num(-ry),
					"H",
					num(r),
					"A",
					num(rx),
					",",
					num(ry),
					" 0 0 1 ",
					num(r),
					",",
					num(ry),
					"H",
					num(l),
					"A",
					num(rx),
					",",
					num(ry),
					" 0 0 1 ",
					num(l),
					",",
					num(-ry),
					`Z"`,
					a,
					"/>",
					`<path d="M`,
					num(r),
					",",
					num(-ry),
					"A",
					num(rx),
					",",
					num(ry),
					" 0 0 0 ",
					num(r),
					",",
					num(ry),
					`" fill="none"`,
					line,
					"/>",
				},
			)
		},
	},
	.Cross_Circ = {
		no_label = true,
		inset = round_inset,
		span = round_span,
		size = fixed_44,
		draw = proc(w, _h: f64, a, line: string) -> string {
			r := w / 2
			k := r * SQRT1_2
			return strings.concatenate(
				{
					`<circle r="`,
					num(r),
					`"`,
					a,
					"/>",
					`<path d="M`,
					num(-k),
					",",
					num(-k),
					"L",
					num(k),
					",",
					num(k),
					"M",
					num(k),
					",",
					num(-k),
					"L",
					num(-k),
					",",
					num(k),
					`" fill="none"`,
					line,
					"/>",
				},
			)
		},
	},
	.St_Rect = {
		span = proc(w, h: f64, sideways: bool) -> f64 {return (sideways ? h : w) - 2 * CORNER - 8},
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 8, th + 2 * PAD_Y + 8, 4}},
		draw = proc(w, h: f64, a, _: string) -> string {
			bw := w - 8
			bh := h - 8
			out := strings.builder_make()
			for i in 0 ..< 3 {
				x := -w / 2 + f64(2 - i) * 4
				y := -h / 2 + f64(i) * 4
				strings.write_string(&out, `<rect x="`)
				strings.write_string(&out, num(x))
				strings.write_string(&out, `" y="`)
				strings.write_string(&out, num(y))
				strings.write_string(&out, `" width="`)
				strings.write_string(&out, num(bw))
				strings.write_string(&out, `" height="`)
				strings.write_string(&out, num(bh))
				strings.write_string(&out, `"`)
				strings.write_string(&out, rounded(a))
				strings.write_string(&out, "/>")
			}
			return strings.to_string(out)
		},
	},
	.Doc = {
		inset = proc(_w, _h: f64, side: int, _t: f64) -> f64 {return side == 2 ? 10 : 0},
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X, th + 2 * PAD_Y + 10, -5}},
		draw = proc(w, h: f64, a, _: string) -> string {return wave(w, h, a)},
	},
	.Flag = {
		inset = proc(_w, _h: f64, side: int, _t: f64) -> f64 {return side & 1 != 0 ? 0 : 8},
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X, th + 2 * PAD_Y + 16, 0}},
		draw = proc(w, h: f64, a, _: string) -> string {
			x := w / 2
			y := h / 2 - 8
			q := w / 4
			return strings.concatenate(
				{
					`<path d="M`,
					num(-x),
					",",
					num(-y),
					"q",
					num(q),
					",-10 ",
					num(2 * q),
					",0t",
					num(2 * q),
					",0V",
					num(y),
					"q",
					num(-q),
					",10 ",
					num(-2 * q),
					",0t",
					num(-2 * q),
					`,0Z"`,
					a,
					"/>",
				},
			)
		},
	},
	.Datastore = {
		size = box,
		span = flat,
		draw = proc(w, h: f64, a, line: string) -> string {
			stroked, _ := strings.replace(a, `stroke="var(--_b)"`, `stroke="none"`, 1)
			return strings.concatenate(
				{
					rect(w, h, stroked),
					`<path d="M`,
					num(-w / 2),
					",",
					num(-h / 2),
					"H",
					num(w / 2),
					"M",
					num(-w / 2),
					",",
					num(h / 2),
					"H",
					num(w / 2),
					`" fill="none"`,
					line,
					"/>",
				},
			)
		},
	},
	.Folder = {
		size = proc(tw, th: f64) -> Shape_Size {return {layout.js_max(tw + 2 * PAD_X, 64), th + 2 * PAD_Y + 8, 4}},
		draw = proc(w, h: f64, a, _: string) -> string {
			x := w / 2
			y := h / 2
			tab := layout.js_min(w * 0.4, 48)
			return path(
				strings.concatenate(
					{
						"M",
						num(-x),
						",",
						num(-y),
						"H",
						num(-x + tab),
						"L",
						num(-x + tab + 8),
						",",
						num(-y + 8),
						"H",
						num(x),
						"V",
						num(y),
						"H",
						num(-x),
						"Z",
					},
				),
				a,
			)
		},
	},
	.Bucket = {
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 20, th + 2 * PAD_Y + 10, 3}},
		inset = proc(_w, h: f64, side: int, _t: f64) -> f64 {return side & 1 != 0 ? h / 12 : 0},
		draw = proc(w, h: f64, a, line: string) -> string {
			x := w / 2
			y := h / 2
			ry: f64 = 5
			taper := h / 6
			return strings.concatenate(
				{
					path(
						strings.concatenate(
							{
								"M",
								num(-x),
								",",
								num(-y + ry),
								"A",
								num(x),
								",",
								num(ry),
								" 0 0 1 ",
								num(x),
								",",
								num(-y + ry),
								"L",
								num(x - taper),
								",",
								num(y - ry),
								"A",
								num(x - taper),
								",",
								num(ry),
								" 0 0 1 ",
								num(-x + taper),
								",",
								num(y - ry),
								"Z",
							},
						),
						a,
					),
					`<path d="M`,
					num(-x),
					",",
					num(-y + ry),
					"A",
					num(x),
					",",
					num(ry),
					" 0 0 0 ",
					num(x),
					",",
					num(-y + ry),
					`" fill="none"`,
					line,
					"/>",
				},
			)
		},
	},
	.Console = {
		span = flat,
		size = proc(tw, th: f64) -> Shape_Size {return {layout.js_max(tw + 2 * PAD_X, 72), th + 2 * PAD_Y + 12, 6}},
		draw = proc(w, h: f64, a, line: string) -> string {
			return strings.concatenate(
				{
					rect(w, h, rounded(a)),
					`<path d="M`,
					num(-w / 2),
					",",
					num(-h / 2 + 12),
					"H",
					num(w / 2),
					"M",
					num(-w / 2 + 7),
					",",
					num(-h / 2 + 4),
					"l3,2.5l-3,2.5M",
					num(-w / 2 + 13),
					",",
					num(-h / 2 + 9),
					`h4" fill="none"`,
					line,
					"/>",
				},
			)
		},
	},
	.Browser = {
		span = flat,
		size = proc(tw, th: f64) -> Shape_Size {return {layout.js_max(tw + 2 * PAD_X, 72), th + 2 * PAD_Y + 12, 6}},
		draw = proc(w, h: f64, a, line: string) -> string {
			dots := strings.builder_make()
			for i in 0 ..< 3 {
				strings.write_string(&dots, `<circle cx="`)
				strings.write_string(&dots, num(-w / 2 + 8 + f64(i) * 7))
				strings.write_string(&dots, `" cy="`)
				strings.write_string(&dots, num(-h / 2 + 6))
				strings.write_string(&dots, `" r="1.5" fill="none"`)
				strings.write_string(&dots, line)
				strings.write_string(&dots, "/>")
			}
			return strings.concatenate(
				{
					rect(w, h, rounded(a)),
					`<path d="M`,
					num(-w / 2),
					",",
					num(-h / 2 + 12),
					"H",
					num(w / 2),
					`" fill="none"`,
					line,
					"/>",
					strings.to_string(dots),
				},
			)
		},
	},
	.Person = {
		size = proc(tw, th: f64) -> Shape_Size {return {layout.js_max(tw + 2 * PAD_X, 56), th + 2 * PAD_Y + 26, 13}},
		draw = proc(w, h: f64, a, _: string) -> string {
			top := -h / 2
			return strings.concatenate(
				{
					`<rect x="`,
					num(-w / 2),
					`" y="`,
					num(top + 26),
					`" width="`,
					num(w),
					`" height="`,
					num(h - 26),
					`" rx="12"`,
					a,
					"/>",
					`<circle cy="`,
					num(top + 14),
					`" r="13"`,
					a,
					"/>",
				},
			)
		},
	},
	.Bang = {
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 28, th + 2 * PAD_Y + 24, 0}},
		inset = proc(_, _: f64, _: int, _: f64) -> f64 {return 3},
		draw = proc(w, h: f64, a, _: string) -> string {
			spikes := 14
			pts := make([dynamic]f64)
			for i in 0 ..< spikes * 2 {
				angle := (math.PI * f64(i)) / f64(spikes) - math.PI / 2
				k := i % 2 == 0 ? 1 : 0.82
				append(&pts, math.cos(angle) * (w / 2) * k, math.sin(angle) * (h / 2) * k)
			}
			return poly(pts[:], a)
		},
	},
	.Cloud = {
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 32, th + 2 * PAD_Y + 24, 0}},
		inset = proc(_w, _h: f64, side: int, _t: f64) -> f64 {return side & 1 != 0 ? 2 : 1},
		draw = proc(w, h: f64, a, _: string) -> string {
			x := w / 2
			y := h / 2
			r := y * 0.55
			return path(
				strings.concatenate(
					{
						"M",
						num(-x + r),
						",",
						num(y),
						"A",
						num(r),
						",",
						num(r),
						" 0 0 1 ",
						num(-x + r * 0.6),
						",",
						num(-y * 0.1),
						"A",
						num(x * 0.42),
						",",
						num(y * 0.7),
						" 0 0 1 ",
						num(-x * 0.1),
						",",
						num(-y * 0.72),
						"A",
						num(x * 0.4),
						",",
						num(y * 0.62),
						" 0 0 1 ",
						num(x * 0.62),
						",",
						num(-y * 0.42),
						"A",
						num(r * 1.05),
						",",
						num(r * 1.05),
						" 0 0 1 ",
						num(x - r),
						",",
						num(y),
						"Z",
					},
				),
				a,
			)
		},
	},
	.Brace = {
		bare = true,
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 12, th + 2 * PAD_Y, 0}},
		draw = proc(w, h: f64, _a, line: string) -> string {
			return strings.concatenate({rect(w, h, ` fill="none" stroke="none"`), brace(-w / 2 + 12, h, -1, line)})
		},
	},
	.Brace_R = {
		bare = true,
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 12, th + 2 * PAD_Y, 0}},
		draw = proc(w, h: f64, _a, line: string) -> string {
			return strings.concatenate({rect(w, h, ` fill="none" stroke="none"`), brace(w / 2 - 12, h, 1, line)})
		},
	},
	.Braces = {
		bare = true,
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 24, th + 2 * PAD_Y, 0}},
		draw = proc(w, h: f64, _a, line: string) -> string {
			return strings.concatenate(
				{rect(w, h, ` fill="none" stroke="none"`), brace(-w / 2 + 12, h, -1, line), brace(w / 2 - 12, h, 1, line)},
			)
		},
	},
	.Bolt = {
		no_label = true,
		size = fixed_36_56,
		inset = proc(w, _h: f64, side: int, _t: f64) -> f64 {return side & 1 != 0 ? w / 4 : 0},
		draw = proc(w, h: f64, a, _: string) -> string {
			return poly({w * 0.15, -h / 2, -w / 2, h * 0.08, -w * 0.05, h * 0.08, -w * 0.15, h / 2, w / 2, -h * 0.08, w * 0.05, -h * 0.08}, a)
		},
	},
	.Lin_Cyl = {
		inset = cap_inset,
		span = proc(w, h: f64, sideways: bool) -> f64 {return sideways ? h - 2 * CORNER - 20 : w * 0.6},
		size = proc(tw, th: f64) -> Shape_Size {
			w := layout.js_max(tw + 2 * PAD_X, 56)
			ry := layout.js_min(12, layout.js_max(6, w / 14))
			return {w, th + 2 * PAD_Y + 2 * ry + 8, ry / 2 + 4}
		},
		draw = proc(w, h: f64, a, line: string) -> string {
			rx := w / 2
			ry := layout.js_min(12, layout.js_max(6, w / 14))
			top := -h / 2 + ry
			bottom := h / 2 - ry
			arc :: proc(y, rx, ry: f64) -> string {
				return strings.concatenate({"M", num(-rx), ",", num(y), "A", num(rx), ",", num(ry), " 0 0 0 ", num(rx), ",", num(y)})
			}
			return strings.concatenate(
				{
					path(
						strings.concatenate(
							{
								"M",
								num(-rx),
								",",
								num(top),
								"A",
								num(rx),
								",",
								num(ry),
								" 0 0 1 ",
								num(rx),
								",",
								num(top),
								"V",
								num(bottom),
								"A",
								num(rx),
								",",
								num(ry),
								" 0 0 1 ",
								num(-rx),
								",",
								num(bottom),
								"Z",
							},
						),
						a,
					),
					`<path d="`,
					arc(top, rx, ry),
					arc(top + 8, rx, ry),
					`" fill="none"`,
					line,
					"/>",
				},
			)
		},
	},
	.Curv_Trap = {
		size = proc(tw, th: f64) -> Shape_Size {
			h := th + 2 * PAD_Y
			return {tw + 2 * PAD_X + h * 0.6, h, 0}
		},
		draw = proc(w, h: f64, a, _: string) -> string {
			x := w / 2
			y := h / 2
			k := h * 0.3
			return path(
				strings.concatenate(
					{
						"M",
						num(-x + k),
						",",
						num(-y),
						"H",
						num(x - k),
						"A",
						num(k),
						",",
						num(y),
						" 0 0 1 ",
						num(x - k),
						",",
						num(y),
						"H",
						num(-x + k),
						"L",
						num(-x),
						",0Z",
					},
				),
				a,
			)
		},
	},
	.Docs = {
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 8, th + 2 * PAD_Y + 18, -1}},
		inset = proc(_w, _h: f64, side: int, _t: f64) -> f64 {return side == 2 ? 10 : 0},
		draw = proc(w, h: f64, a, _: string) -> string {
			out := strings.builder_make()
			for i in 0 ..< 3 {
				strings.write_string(&out, `<g transform="translate(`)
				strings.write_string(&out, js_number(f64(1 - i) * 4))
				strings.write_byte(&out, ',')
				strings.write_string(&out, js_number(f64(i - 1) * 4))
				strings.write_string(&out, `)">`)
				strings.write_string(&out, wave(w - 8, h - 8, a))
				strings.write_string(&out, "</g>")
			}
			return strings.to_string(out)
		},
	},
	.Bow_Rect = {
		size = proc(tw, th: f64) -> Shape_Size {
			h := th + 2 * PAD_Y
			return {tw + 2 * PAD_X + h * 0.4, h, 0}
		},
		inset = proc(_w, h: f64, side: int, _t: f64) -> f64 {return side == 1 ? h * 0.2 : 0},
		draw = proc(w, h: f64, a, _: string) -> string {
			x := w / 2
			y := h / 2
			k := h * 0.2
			return path(
				strings.concatenate(
					{
						"M",
						num(-x + k),
						",",
						num(-y),
						"H",
						num(x),
						"A",
						num(k),
						",",
						num(y),
						" 0 0 0 ",
						num(x),
						",",
						num(y),
						"H",
						num(-x + k),
						"A",
						num(k),
						",",
						num(y),
						" 0 0 1 ",
						num(-x + k),
						",",
						num(-y),
						"Z",
					},
				),
				a,
			)
		},
	},
	.Tag_Rect = {
		size = box,
		span = flat,
		draw = proc(w, h: f64, a, line: string) -> string {
			return strings.concatenate(
				{
					rect(w, h, rounded(a)),
					`<path d="M`,
					num(w / 2 - 12),
					",",
					num(h / 2),
					"L",
					num(w / 2),
					",",
					num(h / 2 - 12),
					`" fill="none"`,
					line,
					"/>",
				},
			)
		},
	},
	.Tag_Doc = {
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X, th + 2 * PAD_Y + 10, -5}},
		inset = proc(_w, _h: f64, side: int, _t: f64) -> f64 {return side == 2 ? 10 : 0},
		draw = proc(w, h: f64, a, line: string) -> string {
			return strings.concatenate(
				{
					wave(w, h, a),
					`<path d="M`,
					num(w / 2 - 12),
					",",
					num(h / 2 - 14),
					"L",
					num(w / 2),
					",",
					num(h / 2 - 26),
					`" fill="none"`,
					line,
					"/>",
				},
			)
		},
	},
	.Lin_Doc = {
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 8, th + 2 * PAD_Y + 10, -5}},
		inset = proc(_w, _h: f64, side: int, _t: f64) -> f64 {return side == 2 ? 10 : 0},
		draw = proc(w, h: f64, a, line: string) -> string {
			return strings.concatenate(
				{wave(w, h, a), `<path d="M`, num(-w / 2 + 8), ",", num(-h / 2), "V", num(h / 2 - 6), `" fill="none"`, line, "/>"},
			)
		},
	},
	.Collapsed_Group = {
		size = proc(tw, th: f64) -> Shape_Size {return {tw + 2 * PAD_X + 8, th + 2 * PAD_Y + 8, -2}},
		draw = proc(w, h: f64, a, _: string) -> string {
			return strings.concatenate(
				{
					`<rect x="`,
					num(-w / 2 + 6),
					`" y="`,
					num(-h / 2 + 8),
					`" width="`,
					num(w - 12),
					`" height="`,
					num(h - 8),
					`"`,
					rounded(a),
					"/>",
					`<rect x="`,
					num(-w / 2),
					`" y="`,
					num(-h / 2),
					`" width="`,
					num(w),
					`" height="`,
					num(h - 4),
					`"`,
					rounded(a),
					"/>",
				},
			)
		},
	},
}

@(private = "file")
brace :: proc(x: f64, h: f64, dir: f64, line: string) -> string {
	y := h / 2
	k := 6 * dir
	return strings.concatenate(
		{
			`<path d="M`,
			num(x),
			",",
			num(-y),
			"q",
			num(k),
			",0 ",
			num(k),
			",6V-6q0,6 ",
			num(k),
			",6q",
			num(-k),
			",0 ",
			num(-k),
			",6V",
			num(y - 6),
			"q0,6 ",
			num(-k),
			`,6" fill="none"`,
			line,
			"/>",
		},
	)
}

@(private = "file")
wave :: proc(w: f64, h: f64, a: string) -> string {
	x := w / 2
	top := -h / 2
	base := h / 2 - 10
	q := w / 4
	return strings.concatenate(
		{`<path d="M`, num(-x), ",", num(top), "H", num(x), "V", num(base), "q", num(-q), ",-12 ", num(-2 * q), ",0t", num(-2 * q), `,0Z"`, a, "/>"},
	)
}

@(private = "file")
FALLBACK :: Shape_Kind.Rect

// Looked up by name, so that names like "constructor" cannot reach Object.prototype.
shape_kind :: proc(shape: string) -> (Shape_Kind, bool) {
	for name, kind in SHAPE_NAMES {
		if name == shape {
			return kind, true
		}
	}
	return FALLBACK, false
}

shape_size :: proc(shape: string, tw, th: f64) -> Shape_Size {
	kind, _ := shape_kind(shape)
	return SHAPES[kind].size(tw, th)
}

draw_shape :: proc(shape: string, w, h: f64, a: string, line: string) -> string {
	kind, _ := shape_kind(shape)
	return SHAPES[kind].draw(w, h, a, line)
}

shape_inset :: proc(shape: string, w, h: f64, side: int, t: f64 = 0) -> f64 {
	kind, found := shape_kind(shape)
	if !found || SHAPES[kind].inset == nil {
		return 0
	}
	return SHAPES[kind].inset(w, h, side, t)
}

// How much of a side of the shape edges may spread along, when the flow runs down or, if `sideways`, across.
shape_span :: proc(shape: string, w, h: f64, sideways: bool) -> f64 {
	kind, found := shape_kind(shape)
	if !found || SHAPES[kind].span == nil {
		return 0
	}
	return layout.js_max(0, SHAPES[kind].span(w, h, sideways))
}

shape_has_label :: proc(shape: string) -> bool {
	kind, found := shape_kind(shape)
	return !found || !SHAPES[kind].no_label
}

shape_filled :: proc(shape: string) -> bool {
	kind, _ := shape_kind(shape)
	return !SHAPES[kind].bare
}

// The side of a node's layout box that a route end lies on: 0 top, 1 right, 2 bottom, 3 left, or -1 for none.
end_side :: proc(route: []f64, at: int, c: layout.CNode) -> int {
	dx := route[at] - c.x
	dy := route[at + 1] - c.y
	if abs(abs(dy) - c.h / 2) < 0.5 {
		return dy < 0 ? 0 : 2
	}
	if abs(abs(dx) - c.w / 2) < 0.5 {
		return dx < 0 ? 3 : 1
	}
	return -1
}

// Moves a route end from a node's layout box onto the outline of the shape drawn in it. The
// upstream's `view` is the shape and its drawn size.
inset_route :: proc(route: []f64, at: int, shape: string, w, h: f64, c: layout.CNode) {
	if c.is_group {
		return
	}
	side := end_side(route, at, c)
	if side == 0 || side == 2 {
		amount := shape_inset(shape, w, h, side, route[at] - c.x) + (c.h - h) / 2
		route[at + 1] += side == 0 ? amount : -amount
	} else if side >= 0 {
		amount := shape_inset(shape, w, h, side, route[at + 1] - c.y) + (c.w - w) / 2
		route[at] += side == 3 ? amount : -amount
	}
}

// `Math.SQRT1_2`.
@(private = "file")
SQRT1_2: f64 : 0.7071067811865476
