// Port of src/diagrams/treemap/layout.ts.
package diagram_treemap

import "core:slice"
import layout "../../layout"
import shared "../../shared"

Box :: struct {
	node:     ^Treemap_Node,
	parent:   ^Box,
	// Position among the top-level nodes of the branch this box belongs to, which picks its color.
	series:   int,
	// A leaf's own value, or the sum of the leaves under a section.
	value:    f64,
	children: [dynamic]^Box,
	// Small sections give their header space to their children.
	headed:   bool,
	header:   f64,
	x:        f64,
	y:        f64,
	w:        f64,
	h:        f64,
}

Insets :: struct {
	gap:    f64,
	// Space a section keeps for its header, and around its children on the other three sides.
	header: f64,
	short:  f64,
	side:   f64,
}

@(private = "file")
box :: proc(node: ^Treemap_Node, parent: ^Box, series: int) -> ^Box {
	v, has := node.value.?
	value := !node.section && has && layout.is_finite(v) && v > 0 ? v : 0
	b := new(Box)
	b^ = {
		node   = node,
		parent = parent,
		series = series,
		value  = value,
	}
	return b
}

@(private = "file")
clamp :: proc(v: f64, low: f64, high: f64) -> f64 {
	return v >= low ? layout.js_min(v, high) : low
}

// Lays out boxes[from..to) in the rectangle as one squarified treemap: rows are added along the
// shorter side, and a row stops growing when another box would make its boxes less square.
@(private = "file")
squarify :: proc(boxes: []^Box, total: f64, x: f64, y: f64, w: f64, h: f64, gap: f64) {
	x, y, w, h := x, y, w, h
	rest := total
	from := 0
	for from < len(boxes) {
		scale := (w * h) / rest
		side := layout.js_min(w, h)
		sum := boxes[from].value * scale
		largest := sum
		worst := layout.js_max((side * side * largest) / (sum * sum), (sum * sum) / (side * side * largest))
		to := from + 1
		for to < len(boxes) {
			smallest := boxes[to].value * scale
			next := sum + smallest
			ratio := layout.js_max((side * side * largest) / (next * next), (next * next) / (side * side * smallest))
			if ratio > worst {
				break
			}
			worst = ratio
			sum = next
			to += 1
		}

		thickness := sum / side
		offset: f64 = 0
		for i in from ..< to {
			b := boxes[i]
			length := i == to - 1 ? side - offset : (b.value * scale) / thickness
			bx := w >= h ? x : x + offset
			by := w >= h ? y + offset : y
			bw := w >= h ? thickness : length
			bh := w >= h ? length : thickness
			// Omit the gap if it would erase the box.
			gx := shared.js_round(bx + bw - gap / 2) > shared.js_round(bx + gap / 2) ? gap / 2 : 0
			gy := shared.js_round(by + bh - gap / 2) > shared.js_round(by + gap / 2) ? gap / 2 : 0
			b.x = shared.js_round(bx + gx)
			b.y = shared.js_round(by + gy)
			b.w = shared.js_round(bx + bw - gx) - b.x
			b.h = shared.js_round(by + bh - gy) - b.y
			offset += length
			rest -= b.value
		}
		if w >= h {
			x += thickness
			w -= thickness
		} else {
			y += thickness
			h -= thickness
		}
		from = to
	}
}

@(private = "file")
Placing :: struct {
	placed: ^[dynamic]^Box,
	gap:    f64,
}

@(private = "file")
place :: proc(p: Placing, children: []^Box, x: f64, y: f64, w: f64, h: f64) {
	w, h := w, h
	shown := make([dynamic]^Box)
	for b in children {
		if b.value > 0 {
			append(&shown, b)
		}
	}
	// .sort((a, b) => b.value - a.value): a value of NaN from the comparator is a tie.
	slice.stable_sort_by(shown[:], proc(a, b: ^Box) -> bool {
		return b.value - a.value < 0
	})
	total: f64 = 0
	for b in shown {
		total += b.value
	}
	if len(shown) == 0 || !layout.is_finite(total) {
		return
	}
	w = layout.js_max(0, w)
	h = layout.js_max(0, h)
	gap := p.gap
	if w > 0 && h > 0 {
		squarify(shown[:], total, x - gap / 2, y - gap / 2, w + gap, h + gap, gap)
	}
	for b in shown {
		x0 := clamp(b.x, x, x + w)
		y0 := clamp(b.y, y, y + h)
		b.w = clamp(b.x + b.w, x0, x + w) - x0
		b.h = clamp(b.y + b.h, y0, y + h) - y0
		b.x = x0
		b.y = y0
		append(p.placed, b)
	}
}

// Returns boxes with positive values, including zero-size boxes, parents before children.
layout_treemap :: proc(roots: []^Treemap_Node, width: f64, height: f64, insets: Insets) -> []^Box {
	top := make([]^Box, len(roots))
	for node, index in roots {
		top[index] = box(node, nil, index)
	}
	all := make([dynamic]^Box)
	append(&all, ..top)
	for i := 0; i < len(all); i += 1 {
		parent := all[i]
		for node in parent.node.children {
			child := box(node, parent, parent.series)
			append(&parent.children, child)
			append(&all, child)
		}
	}
	for i := len(all) - 1; i >= 0; i -= 1 {
		b := all[i]
		if b.parent != nil {
			b.parent.value += b.value
		}
	}

	header, short, side := insets.header, insets.short, insets.side
	placed := make([dynamic]^Box)
	p := Placing{&placed, insets.gap}

	place(p, top, 0, 0, width, height)
	for i := 0; i < len(placed); i += 1 {
		b := placed[i]
		if len(b.children) == 0 {
			continue
		}
		top := b.h - header - side >= 12 ? header : short
		b.headed = b.w > layout.js_max(24, 2 * side) && b.h - top - side >= 8
		b.header = b.headed ? top : 0
		if b.headed {
			place(p, b.children[:], b.x + side, b.y + top, b.w - 2 * side, b.h - top - side)
		} else {
			place(p, b.children[:], b.x, b.y, b.w, b.h)
		}
	}
	return placed[:]
}
