package renderer

import "core:strings"

import "../base"
import "../layout"
import "../text"

// The ops of paper as a file of SVG (a formula for a book): fills,
// glyphs as their outlines, and shapes, as `paper_draw` draws them. A
// line of text, a figure, an image, and a link are not written: no
// caller makes them for a picture. `width` and `height` are its size in
// points, from (0, 0).
ops_svg :: proc(ops: []layout.Paper_Op, width, height: f32, out: ^strings.Builder) {
	strings.write_string(out, `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 `)
	base.write_number(out, f64(width))
	strings.write_byte(out, ' ')
	base.write_number(out, f64(height))
	strings.write_string(out, `" width="`)
	base.write_number(out, f64(width))
	strings.write_string(out, `" height="`)
	base.write_number(out, f64(height))
	strings.write_string(out, `">`)
	for op in ops {
		#partial switch o in op {
		case layout.Paper_Fill:
			if o.color.a == 0 || o.w <= 0 || o.h <= 0 {
				continue
			}
			strings.write_string(out, `<rect x="`)
			base.write_number(out, f64(o.x))
			strings.write_string(out, `" y="`)
			base.write_number(out, f64(o.y))
			strings.write_string(out, `" width="`)
			base.write_number(out, f64(o.w))
			strings.write_string(out, `" height="`)
			base.write_number(out, f64(o.h))
			if o.radius > 0 {
				strings.write_string(out, `" rx="`)
				base.write_number(out, f64(o.radius))
			}
			svg_paint(out, o.color, o.ring)
		case layout.Paper_Glyph:
			strings.write_string(out, `<path d="`)
			text.glyph_svg_path(o.font, o.id, o.x, o.y, out)
			svg_paint(out, o.color, 0)
		case layout.Paper_Shape:
			if len(o.steps) == 0 || o.size <= 0 {
				continue
			}
			strings.write_string(out, `<path d="`)
			svg_steps(out, o.steps, o.x, o.y, o.size)
			svg_paint(out, o.color, o.fill ? 0 : layout.shape_line_width(o.size))
		}
	}
	strings.write_string(out, "</svg>")
}

// The end of an element: its fill, or a line of a width along it.
@(private = "file")
svg_paint :: proc(out: ^strings.Builder, color: base.Color, line: f32) {
	if line > 0 {
		strings.write_string(out, `" fill="none" stroke="`)
		base.css_color(out, color)
		strings.write_string(out, `" stroke-width="`)
		base.write_number(out, f64(line))
	} else {
		strings.write_string(out, `" fill="`)
		base.css_color(out, color)
	}
	strings.write_string(out, `"/>`)
}

// The steps of a path in a box of `size` from (x, y), as SVG writes them.
@(private = "file")
svg_steps :: proc(out: ^strings.Builder, steps: []base.Step, x, y, size: f32) {
	point :: proc(out: ^strings.Builder, x, y: f32) {
		base.write_number(out, f64(x))
		strings.write_byte(out, ' ')
		base.write_number(out, f64(y))
		strings.write_byte(out, ' ')
	}
	for step in steps {
		switch step.op {
		case .Move:
			strings.write_byte(out, 'M')
		case .Line:
			strings.write_byte(out, 'L')
		case .Cubic:
			strings.write_byte(out, 'C')
			point(out, x + step.x1 * size, y + step.y1 * size)
			point(out, x + step.x2 * size, y + step.y2 * size)
		case .Quad:
			strings.write_byte(out, 'Q')
			point(out, x + step.x1 * size, y + step.y1 * size)
		case .Close:
			strings.write_byte(out, 'Z')
			continue
		}
		point(out, x + step.x * size, y + step.y * size)
	}
}
