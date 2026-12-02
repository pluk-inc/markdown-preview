// Port of src/diagrams/cynefin/boundaries.ts.
package diagram_cynefin

import "core:strings"
import shared "../../shared"
import layout "../../layout"

// The geometry of Mermaid's Cynefin boundaries: seeded wavy lines between the domains and the
// S-shaped cliff between Clear and Chaotic. Curves are flat lists of numbers: a start point, then
// six numbers (two control points and an end point) per cubic segment.

// mulberry32, one step. The int32 arithmetic of the upstream is u32 arithmetic here: the bits
// are the same.
seeded_random :: proc "contextless" (seed: f64) -> f64 {
	t := u32(i32(layout.js_to_int32(seed + 0x6d2b79f5)))
	t = (t ~ (t >> 15)) * (t | 1)
	t ~= t + (t ~ (t >> 7)) * (t | 61)
	return f64(t ~ (t >> 14)) / 4294967296
}

// Over the UTF-16 units of the text, as `charCodeAt` reads them.
hash_string :: proc(str: string) -> f64 {
	hash: u32 = 0
	for unit in shared.utf16_units(str) {
		hash = (hash << 5) - hash + u32(unit)
	}
	return f64(i32(hash))
}

// A configured seed other than zero wins; otherwise the seed comes from the diagram's id.
resolve_seed :: proc(configured: f64, id: string) -> f64 {
	if configured != 0 {
		return configured
	}
	return hash_string(id)
}

Wave_Options :: struct {
	segments:      int,
	vertical:      bool,
	// Multipliers Mermaid uses to vary the seed per point and per control point.
	point_step:    f64,
	control_step:  f64,
	control_shift: f64,
	pin_start:     bool,
	pin_end:       bool,
}

FOLD :: Wave_Options {
	segments      = 7,
	vertical      = true,
	point_step    = 17,
	control_step  = 31,
	control_shift = 7,
}
HORIZON :: Wave_Options {
	segments      = 7,
	vertical      = false,
	point_step    = 23,
	control_step  = 37,
	control_shift = 11,
}

// A wavy line along one axis from `from` to `to`, centered on `center` in the other axis.
// Points jitter by up to the amplitude; a pinned end stays on the center line.
wave :: proc(from, to, center, seed, amplitude: f64, o: Wave_Options) -> []f64 {
	step := (to - from) / f64(o.segments)
	along := make([]f64, o.segments + 1)
	across := make([]f64, o.segments + 1)
	for i in 0 ..= o.segments {
		pinned := (i == 0 && o.pin_start) || (i == o.segments && o.pin_end)
		along[i] = from + f64(i) * step
		across[i] = pinned ? center : center + seeded_random(seed + f64(i) * o.point_step) * amplitude * 2 - amplitude
	}
	out := make([dynamic]f64, 0, 2 + 6 * o.segments)
	if o.vertical {
		append(&out, across[0], along[0])
	} else {
		append(&out, along[0], across[0])
	}
	for i in 0 ..< o.segments {
		mid := (along[i] + along[i + 1]) / 2
		offset := amplitude * 1.5 * (i % 2 == 0 ? 1 : -1) * seeded_random(seed + f64(i) * o.control_step + o.control_shift)
		if o.vertical {
			append(&out, across[i] + offset, mid, across[i + 1] - offset, mid, across[i + 1], along[i + 1])
		} else {
			append(&out, mid, across[i] + offset, mid, across[i + 1] - offset, along[i + 1], across[i + 1])
		}
	}
	return out[:]
}

// The cliff: a steep S from (cx, top) down to (cx, bottom).
cliff :: proc(cx, top, bottom, amplitude: f64) -> []f64 {
	h := bottom - top
	out := make([]f64, 14)
	values := [14]f64 {
		cx, top,
		cx + amplitude, top + h * 0.2, cx - amplitude * 1.5, top + h * 0.55, cx + amplitude * 0.5, top + h * 0.75,
		cx - amplitude, top + h * 0.85, cx + amplitude * 0.3, top + h * 0.95, cx, bottom,
	}
	copy(out, values[:])
	return out
}

@(private = "file")
segment :: proc(b: ^strings.Builder, a, b2, c, d, e, f: f64) {
	strings.write_byte(b, 'C')
	strings.write_string(b, shared.num(a))
	strings.write_byte(b, ',')
	strings.write_string(b, shared.num(b2))
	strings.write_byte(b, ' ')
	strings.write_string(b, shared.num(c))
	strings.write_byte(b, ',')
	strings.write_string(b, shared.num(d))
	strings.write_byte(b, ' ')
	strings.write_string(b, shared.num(e))
	strings.write_byte(b, ',')
	strings.write_string(b, shared.num(f))
}

// Path commands that continue from the curve's start point to its end.
forward :: proc(curve: []f64) -> string {
	b := strings.builder_make()
	for i := 2; i < len(curve); i += 6 {
		segment(&b, curve[i], curve[i + 1], curve[i + 2], curve[i + 3], curve[i + 4], curve[i + 5])
	}
	return strings.to_string(b)
}

// Path commands that continue from the curve's end point back to its start.
backward :: proc(curve: []f64) -> string {
	b := strings.builder_make()
	for i := len(curve) - 6; i >= 2; i -= 6 {
		segment(&b, curve[i + 2], curve[i + 3], curve[i], curve[i + 1], curve[i - 2], curve[i - 1])
	}
	return strings.to_string(b)
}

curve_path :: proc(curve: []f64) -> string {
	return strings.concatenate({"M", shared.num(curve[0]), ",", shared.num(curve[1]), forward(curve)})
}

ellipse_path :: proc(cx, cy, rx, ry: f64) -> string {
	r := strings.concatenate({shared.num(rx), ",", shared.num(ry)})
	return strings.concatenate(
		{
			"M",
			shared.num(cx - rx),
			",",
			shared.num(cy),
			"A",
			r,
			" 0 1,1 ",
			shared.num(cx + rx),
			",",
			shared.num(cy),
			"A",
			r,
			" 0 1,1 ",
			shared.num(cx - rx),
			",",
			shared.num(cy),
			"Z",
		},
	)
}
