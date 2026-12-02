// Port of src/diagrams/block/arrows.ts.
package diagram_block

import "core:strings"
import layout_ "../../layout"
import shared "../../shared"

RIGHT :: 1
LEFT :: 2
UP :: 4
DOWN :: 8

// How far a head reaches past each side of its shaft.
OVERHANG :: 7
@(private = "file")
MAX_DEPTH :: 20
@(private = "file")
NUB :: 12

Arrow_Size :: struct {
	w:  f64,
	h:  f64,
	// Shift of the label from the center, away from the heads.
	dx: f64,
	dy: f64,
}

// Mermaid compares directions exactly, so `( up )` draws no arrow there. Here spaces are ignored.
arrow_mask :: proc(directions: []string) -> int {
	mask := 0
	for direction in directions {
		switch shared.js_trim(direction) {
		case "right":
			mask |= RIGHT
		case "left":
			mask |= LEFT
		case "up":
			mask |= UP
		case "down":
			mask |= DOWN
		case "x":
			mask |= RIGHT | LEFT
		case "y":
			mask |= UP | DOWN
		}
	}
	return mask
}

@(private = "file")
bit :: proc(mask: int, flag: int) -> f64 {
	return mask & flag != 0 ? 1 : 0
}

// An arrow along one axis has a shaft and heads wider than it. One that points along both axes
// is a box with a small point on each side it names.
//
// The upstream's 'x', 'y' and '' are the bytes 'x', 'y' and 0.
arrow_axis :: proc(mask: int) -> u8 {
	if mask != 0 && mask & (UP | DOWN) == 0 {
		return 'x'
	}
	if mask != 0 && mask & (RIGHT | LEFT) == 0 {
		return 'y'
	}
	return 0
}

arrow_size :: proc(mask: int, tw: f64, th: f64) -> Arrow_Size {
	axis := arrow_axis(mask)
	across := bit(mask, LEFT) - bit(mask, RIGHT)
	along := bit(mask, UP) - bit(mask, DOWN)
	if axis == 'x' {
		h := layout_.js_max(th + 8, 14) + 2 * OVERHANG
		depth := layout_.js_min(h / 2, MAX_DEPTH)
		return {w = layout_.js_max(tw + 12, 16) + depth * (mask == (RIGHT | LEFT) ? 2 : 1), h = h, dx = (across * depth) / 2, dy = 0}
	}
	if axis == 'y' {
		w := layout_.js_max(tw + 16, 14) + 2 * OVERHANG
		depth := layout_.js_min(w / 2, MAX_DEPTH)
		return {w = w, h = layout_.js_max(th + 8, 16) + depth * (mask == (UP | DOWN) ? 2 : 1), dx = 0, dy = (along * depth) / 2}
	}
	return {
		w = layout_.js_max(tw + 16, 24) + NUB * (bit(mask, LEFT) + bit(mask, RIGHT)),
		h = layout_.js_max(th + 8, 24) + NUB * (bit(mask, UP) + bit(mask, DOWN)),
		dx = (across * NUB) / 2,
		dy = (along * NUB) / 2,
	}
}

draw_arrow :: proc(mask: int, w: f64, h: f64, attrs: string) -> string {
	axis := arrow_axis(mask)
	x := w / 2
	y := h / 2
	p := make([dynamic]f64, 0, 24)
	if axis == 'x' {
		depth := layout_.js_min(y, MAX_DEPTH)
		s := y - OVERHANG
		x0 := mask & LEFT != 0 ? -x + depth : -x
		x1 := mask & RIGHT != 0 ? x - depth : x
		append(&p, x0, -s, x1, -s)
		if mask & RIGHT != 0 {
			append(&p, x1, -y, x, 0, x1, y)
		}
		append(&p, x1, s, x0, s)
		if mask & LEFT != 0 {
			append(&p, x0, y, -x, 0, x0, -y)
		}
	} else if axis == 'y' {
		depth := layout_.js_min(x, MAX_DEPTH)
		s := x - OVERHANG
		y0 := mask & UP != 0 ? -y + depth : -y
		y1 := mask & DOWN != 0 ? y - depth : y
		append(&p, s, y0, s, y1)
		if mask & DOWN != 0 {
			append(&p, x, y1, 0, y, -x, y1)
		}
		append(&p, -s, y1, -s, y0)
		if mask & UP != 0 {
			append(&p, -x, y0, 0, -y, x, y0)
		}
	} else {
		x0 := mask & LEFT != 0 ? -x + NUB : -x
		x1 := mask & RIGHT != 0 ? x - NUB : x
		y0 := mask & UP != 0 ? -y + NUB : -y
		y1 := mask & DOWN != 0 ? y - NUB : y
		cx := (x0 + x1) / 2
		cy := (y0 + y1) / 2
		kx := layout_.js_min(10, (x1 - x0) / 2)
		ky := layout_.js_min(10, (y1 - y0) / 2)
		append(&p, x0, y0)
		if mask & UP != 0 {
			append(&p, cx - kx, y0, cx, -y, cx + kx, y0)
		}
		append(&p, x1, y0)
		if mask & RIGHT != 0 {
			append(&p, x1, cy - ky, x, cy, x1, cy + ky)
		}
		append(&p, x1, y1)
		if mask & DOWN != 0 {
			append(&p, cx + kx, y1, cx, y, cx - kx, y1)
		}
		append(&p, x0, y1)
		if mask & LEFT != 0 {
			append(&p, x0, cy + ky, -x, cy, x0, cy - ky)
		}
	}
	b := strings.builder_make()
	strings.write_string(&b, `<polygon points="`)
	for i := 0; i < len(p); i += 2 {
		if i > 0 {
			strings.write_byte(&b, ' ')
		}
		strings.write_string(&b, shared.num(p[i]))
		strings.write_byte(&b, ',')
		strings.write_string(&b, shared.num(p[i + 1]))
	}
	strings.write_string(&b, `" stroke-linejoin="round"`)
	strings.write_string(&b, attrs)
	strings.write_string(&b, "/>")
	return strings.to_string(b)
}
