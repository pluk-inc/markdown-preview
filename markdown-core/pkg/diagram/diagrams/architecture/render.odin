// Port of src/diagrams/architecture/render.ts.
package diagram_architecture

import "core:math"
import "core:slice"
import "core:strings"
import common "../common"
import layout "../../layout"
import shared "../../shared"

@(private = "file")
STUB :: 12
@(private = "file")
CORNER :: 6
@(private = "file")
LABEL_GAP :: 4
@(private = "file")
DOT :: 3
@(private = "file")
DX := [4]f64{-1, 1, 0, 0}
@(private = "file")
DY := [4]f64{0, 0, -1, 1}

num :: shared.num

@(private = "file")
setting :: proc(config: shared.Config, key: string, fallback: f64, lo: f64, hi: f64) -> f64 {
	section, _ := shared.yaml_get(config, "architecture")
	record, is_record := shared.yaml_record(section)
	value: shared.Yaml_Value
	if is_record {
		value, _ = shared.yaml_get(record, key)
	}
	if n, ok := value.(f64); ok && layout.is_finite(n) {
		return math.min(hi, math.max(lo, n))
	}
	return fallback
}

// Maps the grid lines in use to consecutive indexes, so empty rows and columns take no room.
@(private = "file")
rank :: proc(values: []int) -> map[int]int {
	out := make(map[int]int)
	slice.sort(values)
	for value in values {
		if value not_in out {
			out[value] = len(out)
		}
	}
	return out
}

@(private = "file")
icon_slot :: proc(name: string, x: f64, y: f64, side: f64, icons: Maybe(shared.Icon_Resolver)) -> string {
	inner: string
	found := false
	if resolver, ok := icons.?; ok {
		inner, found = resolver.resolve(resolver.data, shared.usv(name))
	}
	if !found {
		inner = builtin_icon(name)
	}
	return strings.concatenate(
		{
			`<svg class="diagram-icon" data-icon="`,
			shared.esc_text(name),
			`" x="`,
			num(x),
			`" y="`,
			num(y),
			`" width="`,
			num(side),
			`" height="`,
			num(side),
			`" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">`,
			inner,
			"</svg>",
		},
	)
}

// Cuts a label down to a box, ending what is left with an ellipsis.
@(private = "file")
fit :: proc(label: shared.Label, max_width: f64, max_lines: int, measurer: shared.Text_Measurer) -> shared.Label {
	cut := len(label.lines) > max_lines
	if !cut && label.width <= max_width {
		return label
	}
	dots := shared.measure(measurer, "…", label.size, {})
	lines := make([dynamic][]shared.Span)
	widths := make([dynamic]f64)
	widest: f64 = 0
	for i in 0 ..< min(max_lines, len(label.lines)) {
		line := make([dynamic]shared.Span, 0, len(label.lines[i]) + 1)
		append(&line, ..label.lines[i])
		width := label.widths[i]
		if width > max_width || (cut && i == max_lines - 1) {
			for {
				if len(line) == 0 {
					append(&line, shared.Span{text = "…", style = {}, width = dots})
					width = dots
					break
				}
				span := &line[len(line) - 1]
				rest := width - span.width
				if span.icon == nil && rest + dots < max_width {
					units := shared.utf16_units(span.text)
					lo := 0
					hi := len(units)
					for lo < hi {
						mid := (lo + hi + 1) >> 1
						if rest + shared.measure(measurer, shared.utf16_text(units[:mid]), label.size, span.style) + dots <= max_width {
							lo = mid
						} else {
							hi = mid - 1
						}
					}
					code := lo > 0 ? units[lo - 1] : 0
					if code >= 0xd800 && code <= 0xdbff {
						lo -= 1
					}
					span.text = strings.concatenate({shared.js_trim_end(shared.utf16_text(units[:lo])), "…"})
					span.width = shared.measure(measurer, span.text, label.size, span.style)
					width = rest + span.width
					break
				}
				pop(&line)
				width = rest
			}
		}
		append(&lines, line[:])
		append(&widths, width)
		widest = layout.js_max(widest, width)
	}
	out := label
	out.lines = lines[:]
	out.widths = widths[:]
	out.width = widest
	out.height = f64(len(lines)) * label.line_height
	return out
}

@(private = "file")
Port :: struct {
	x:    f64,
	y:    f64,
	dx:   f64,
	dy:   f64,
	// The box the route has to stay out of when it cannot leave straight.
	x0:   f64,
	y0:   f64,
	x1:   f64,
	y1:   f64,
	// How far short of the port an arrowhead stops: the radius of a junction's dot.
	gap:  f64,
	// Set where a junction is reached through the border of its group: the line carries on to the junction.
	wire: bool,
}

// An orthogonal route from one port to another, each left along its side's normal.
@(private = "file")
route :: proc(s: Port, e: Port) -> [dynamic]f64 {
	list :: proc(values: ..f64) -> [dynamic]f64 {
		out := make([dynamic]f64, 0, len(values) + 4)
		append(&out, ..values)
		return out
	}
	sx, sy, sdx, sdy := s.x, s.y, s.dx, s.dy
	ex, ey, edx, edy := e.x, e.y, e.dx, e.dy
	s1x := sx + sdx * STUB
	s1y := sy + sdy * STUB
	e1x := ex + edx * STUB
	e1y := ey + edy * STUB
	if sdx * edx + sdy * edy == 0 {
		cx := sdx != 0 ? ex : sx
		cy := sdx != 0 ? sy : ey
		if (cx - sx) * sdx + (cy - sy) * sdy > 0 && (cx - ex) * edx + (cy - ey) * edy > 0 {
			return list(sx, sy, cx, cy, ex, ey)
		}
		return sdx != 0 ? list(sx, sy, s1x, s1y, s1x, e1y, e1x, e1y, ex, ey) : list(sx, sy, s1x, s1y, e1x, s1y, e1x, e1y, ex, ey)
	}
	sideways := sdx != 0
	offset := sideways ? ey - sy : ex - sx
	if sdx == -edx && sdy == -edy {
		ahead := (ex - sx) * sdx + (ey - sy) * sdy
		if ahead > 0 {
			if abs(offset) < 0.5 {
				return list(sx, sy, ex, ey)
			}
			// Turn midway between the two boxes, which is clear of both titles, when there is such a place.
			if sideways {
				lo := sdx > 0 ? s.x1 : e.x1
				hi := sdx > 0 ? e.x0 : s.x0
				mx := lo < hi ? (lo + hi) / 2 : (sx + ex) / 2
				return list(sx, sy, mx, sy, mx, ey, ex, ey)
			}
			lo := sdy > 0 ? s.y1 : e.y1
			hi := sdy > 0 ? e.y0 : s.y0
			my := lo < hi ? (lo + hi) / 2 : (sy + ey) / 2
			return list(sx, sy, sx, my, ex, my, ex, ey)
		}
	} else if abs(offset) >= 1 {
		if sideways {
			x := sdx > 0 ? layout.js_max(sx, ex) + STUB : layout.js_min(sx, ex) - STUB
			return list(sx, sy, x, sy, x, ey, ex, ey)
		}
		y := sdy > 0 ? layout.js_max(sy, ey) + STUB : layout.js_min(sy, ey) - STUB
		return list(sx, sy, sx, y, ex, y, ex, ey)
	}
	// The straight way is blocked by one of the two nodes: go between them, or around both.
	if sideways {
		lane :=
			s.y1 + STUB <= e.y0 ? (s.y1 + e.y0) / 2 : e.y1 + STUB <= s.y0 ? (e.y1 + s.y0) / 2 : layout.js_max(s.y1, e.y1) + STUB
		return list(sx, sy, s1x, sy, s1x, lane, e1x, lane, e1x, ey, ex, ey)
	}
	lane := s.x1 + STUB <= e.x0 ? (s.x1 + e.x0) / 2 : e.x1 + STUB <= s.x0 ? (e.x1 + s.x0) / 2 : layout.js_max(s.x1, e.x1) + STUB
	return list(sx, sy, sx, s1y, lane, s1y, lane, e1y, ex, e1y, ex, ey)
}

// Drops repeated points and joins runs that continue in a straight line.
@(private = "file")
simplify :: proc(p: []f64) -> []f64 {
	out := make([dynamic]f64, 0, len(p))
	append(&out, p[0], p[1])
	for i := 2; i < len(p); i += 2 {
		x := p[i]
		y := p[i + 1]
		n := len(out)
		same_x := abs(x - out[n - 2]) < 0.01
		same_y := abs(y - out[n - 1]) < 0.01
		if same_x && same_y {
			continue
		}
		if n >= 4 && ((same_x && abs(out[n - 4] - out[n - 2]) < 0.01) || (same_y && abs(out[n - 3] - out[n - 1]) < 0.01)) {
			out[n - 2] = x
			out[n - 1] = y
		} else {
			append(&out, x, y)
		}
	}
	return out[:]
}

@(private = "file")
path_data :: proc(p: []f64, start_trim: f64, end_trim: f64) -> string {
	n := len(p) / 2
	xs := make([]f64, n)
	ys := make([]f64, n)
	for i in 0 ..< n {
		xs[i] = p[i * 2]
		ys[i] = p[i * 2 + 1]
	}
	trim :: proc(xs, ys: []f64, at: int, toward: int, amount: f64) {
		len := layout.js_hypot(xs[toward] - xs[at], ys[toward] - ys[at])
		t := layout.js_min(amount, layout.js_max(0, len - 1))
		if len > 0 && t > 0 {
			xs[at] += ((xs[toward] - xs[at]) / len) * t
			ys[at] += ((ys[toward] - ys[at]) / len) * t
		}
	}
	trim(xs, ys, 0, 1, start_trim)
	trim(xs, ys, n - 1, n - 2, end_trim)
	b := strings.builder_make()
	strings.write_byte(&b, 'M')
	strings.write_string(&b, num(xs[0]))
	strings.write_byte(&b, ',')
	strings.write_string(&b, num(ys[0]))
	for i in 1 ..< n - 1 {
		before := layout.js_hypot(xs[i] - xs[i - 1], ys[i] - ys[i - 1])
		after := layout.js_hypot(xs[i + 1] - xs[i], ys[i + 1] - ys[i])
		r := layout.js_min(CORNER, layout.js_min(before / 2, after / 2))
		if r < 0.5 {
			strings.write_byte(&b, 'L')
			strings.write_string(&b, num(xs[i]))
			strings.write_byte(&b, ',')
			strings.write_string(&b, num(ys[i]))
			continue
		}
		in_x := xs[i] - ((xs[i] - xs[i - 1]) / before) * r
		in_y := ys[i] - ((ys[i] - ys[i - 1]) / before) * r
		out_x := xs[i] + ((xs[i + 1] - xs[i]) / after) * r
		out_y := ys[i] + ((ys[i + 1] - ys[i]) / after) * r
		strings.write_byte(&b, 'L')
		strings.write_string(&b, num(in_x))
		strings.write_byte(&b, ',')
		strings.write_string(&b, num(in_y))
		strings.write_byte(&b, 'Q')
		strings.write_string(&b, num(xs[i]))
		strings.write_byte(&b, ',')
		strings.write_string(&b, num(ys[i]))
		strings.write_byte(&b, ' ')
		strings.write_string(&b, num(out_x))
		strings.write_byte(&b, ',')
		strings.write_string(&b, num(out_y))
	}
	strings.write_byte(&b, 'L')
	strings.write_string(&b, num(xs[n - 1]))
	strings.write_byte(&b, ',')
	strings.write_string(&b, num(ys[n - 1]))
	return strings.to_string(b)
}

// What the upstream's `draw` reads: the closure of `renderArchitecture`.
@(private = "file")
Draw_Data :: struct {
	model:   ^Architecture_Db,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_architecture :: proc(model: ^Architecture_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	data := Draw_Data{model, config, options}
	return common.tighten(options, proc(data: rawptr, tight: bool) -> (shared.Rendered, ^shared.Error) {
			d := (^Draw_Data)(data)
			return draw(d.model, d.config, d.options, tight), nil
		}, &data)
}

// The state that the upstream's `draw` shares with its inner functions.
@(private = "file")
Layout :: struct {
	nodes:       []Arch_Node,
	grid:        Grid,
	labels:      []shared.Label,
	box_w:       []f64,
	box_h:       []f64,
	node_col:    []int,
	node_row:    []int,
	col_w:       []f64,
	row_h:       []f64,
	c0, c1:      []int,
	r0, r1:      []int,
	ins_l:       []f64,
	ins_r:       []f64,
	ins_t:       []f64,
	ins_b:       []f64,
	big_x:       []f64,
	big_y:       []f64,
	half:        f64,
}

@(private = "file")
left :: proc(l: ^Layout, g: int) -> f64 {
	return l.big_x[l.c0[g]] - l.ins_l[g]
}

@(private = "file")
right :: proc(l: ^Layout, g: int) -> f64 {
	return l.big_x[l.c1[g]] + l.col_w[l.c1[g]] + l.ins_r[g]
}

@(private = "file")
top :: proc(l: ^Layout, g: int) -> f64 {
	return l.big_y[l.r0[g]] - l.ins_t[g]
}

@(private = "file")
bottom :: proc(l: ^Layout, g: int) -> f64 {
	return l.big_y[l.r1[g]] + l.row_h[l.r1[g]] + l.ins_b[g]
}

@(private = "file")
center_x :: proc(l: ^Layout, i: int) -> f64 {
	return l.big_x[l.node_col[i]] + l.col_w[l.node_col[i]] / 2
}

@(private = "file")
port :: proc(l: ^Layout, i: int, side: int, via_group: bool) -> Port {
	dx := DX[side]
	dy := DY[side]
	cx := center_x(l, i)
	y := l.big_y[l.node_row[i]]
	half := l.half
	p := Port {
		x    = cx,
		y    = y + half,
		dx   = dx,
		dy   = dy,
		x0   = cx - l.box_w[i] / 2,
		y0   = y,
		x1   = cx + l.box_w[i] / 2,
		y1   = y + l.box_h[i],
		gap  = 0,
		wire = false,
	}
	if l.nodes[i].junction {
		p.x0 = cx
		p.x1 = cx
		p.y0 = p.y
		p.y1 = p.y
		p.gap = DOT
	} else if dx != 0 {
		p.x = cx + dx * half
	} else {
		p.y = dy < 0 ? y : y + l.box_h[i] + (l.labels[i].height > 0 ? 2 : 0)
	}
	g := via_group ? l.grid.node_parent[i] : -1
	if g >= 0 {
		p.x0 = left(l, g)
		p.x1 = right(l, g)
		p.y0 = top(l, g)
		p.y1 = bottom(l, g)
		p.gap = 0
		p.wire = l.nodes[i].junction
		if dx != 0 {
			p.x = dx < 0 ? p.x0 : p.x1
		} else {
			p.y = dy < 0 ? p.y0 : p.y1
		}
	}
	return p
}

@(private = "file")
draw :: proc(model: ^Architecture_Db, config: shared.Config, options: shared.Render_Options, tight: bool) -> shared.Rendered {
	icon_size := setting(config, "iconSize", 48, 8, 512)
	size := setting(config, "fontSize", options.font_size.? or_else 16, 4, 128)
	group_pad := math.min(setting(config, "padding", 20, 0, 256), tight ? 12 : math.INF_F64)
	small := shared.js_round(size * 0.875)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	icons := options.icons
	half := icon_size / 2

	nodes := model.node_list[:]
	groups := model.group_list[:]
	N := len(nodes)
	G := len(groups)
	grid := place_on_grid(nodes, groups, model.edges[:], model.layout_hints[:])
	index := make(map[string]int)
	for node, i in nodes {
		index[node.id] = i
	}

	// A service is its icon square with the title beneath; a junction takes the same room.
	labels := make([]shared.Label, N)
	box_w := make([]f64, N)
	box_h := make([]f64, N)
	wrap := tight ? math.max(icon_size, 64) : math.max(icon_size * 2.25, 96)
	for i in 0 ..< N {
		node := nodes[i]
		raw := node.junction ? "" : node.title.? or_else ""
		label := shared.layout_label(raw, true, measurer, size, wrap)
		labels[i] = label
		box_w[i] = layout.js_max(icon_size, 2 * math.ceil(label.width / 2))
		box_h[i] = icon_size + (label.height > 0 ? LABEL_GAP + label.height : 0)
	}

	col_values := make([dynamic]int)
	row_values := make([dynamic]int)
	for i in 0 ..< N {
		append(&col_values, grid.col[i])
		append(&row_values, grid.row[i])
	}
	for g in 0 ..< G {
		if !grid.group_empty[g] {
			continue
		}
		append(&col_values, grid.group_col[g])
		append(&row_values, grid.group_row[g])
	}
	col_of := rank(col_values[:])
	row_of := rank(row_values[:])
	C := len(col_of)
	R := len(row_of)
	col_w := make([]f64, C)
	row_h := make([]f64, R)
	gap := tight ? math.max(24, 2 * STUB) : math.max(40, shared.js_round(icon_size * 0.75))
	gap_x := make([]f64, C)
	slice.fill(gap_x, gap)
	gap_y := make([]f64, R)
	slice.fill(gap_y, gap)
	node_col := make([]int, N)
	node_row := make([]int, N)
	for i in 0 ..< N {
		c := col_of[grid.col[i]]
		r := row_of[grid.row[i]]
		node_col[i] = c
		node_row[i] = r
		col_w[c] = layout.js_max(col_w[c], box_w[i])
		row_h[r] = layout.js_max(row_h[r], box_h[i])
	}
	for g in 0 ..< G {
		if !grid.group_empty[g] {
			continue
		}
		c := col_of[grid.group_col[g]]
		r := row_of[grid.group_row[g]]
		col_w[c] = layout.js_max(col_w[c], icon_size)
		row_h[r] = layout.js_max(row_h[r], half)
	}

	// An edge label needs the gap its edge crosses to be wide enough to hold it.
	E := len(model.edges)
	edge_labels := make([]shared.Label, E)
	ends := make([]int, E * 2)
	for k in 0 ..< E {
		edge := model.edges[k]
		a := index[edge.lhs_id] or_else -1
		b := index[edge.rhs_id] or_else -1
		ends[k * 2] = a
		ends[k * 2 + 1] = b
		label := shared.layout_label(edge.title.? or_else "", true, measurer, small, 160)
		edge_labels[k] = label
		if label.width == 0 || a < 0 || b < 0 {
			continue
		}
		if node_col[a] != node_col[b] {
			c := min(node_col[a], node_col[b])
			gap_x[c] = layout.js_max(gap_x[c], math.ceil(label.width) + 28)
		} else {
			col_w[node_col[a]] = layout.js_max(col_w[node_col[a]], 2 * math.ceil(label.width / 2) + 8)
			if node_row[a] != node_row[b] {
				r := min(node_row[a], node_row[b])
				gap_y[r] = layout.js_max(gap_y[r], math.ceil(label.height) + 24)
			}
		}
	}

	// Room around each group, kept on the rows and columns at its edges. A group that shares an
	// edge with a group inside it stands that much further out. Children come after their parents,
	// so walking backwards settles every group before the one that holds it.
	group_labels := make([]shared.Label, G)
	c0 := make([]int, G)
	c1 := make([]int, G)
	r0 := make([]int, G)
	r1 := make([]int, G)
	ins_l := make([]f64, G)
	ins_r := make([]f64, G)
	ins_t := make([]f64, G)
	ins_b := make([]f64, G)
	head_w := make([]f64, G)
	head_h := make([]f64, G)
	col_l := make([]f64, C)
	col_r := make([]f64, C)
	row_t := make([]f64, R)
	row_b := make([]f64, R)
	badge := shared.js_round(size * 1.25)
	for g in 0 ..< G {
		c0[g] = col_of[grid.group_col[g]]
		c1[g] = col_of[grid.group_col[g] + grid.group_cols[g] - 1]
		r0[g] = row_of[grid.group_row[g]]
		r1[g] = row_of[grid.group_row[g] + grid.group_rows[g] - 1]
		label := shared.layout_label(
			groups[g].title.? or_else "",
			true,
			measurer,
			size,
			tight ? math.max(80, common.title_room(options) / 2) : 320,
		)
		group_labels[g] = label
		icon: f64 = (groups[g].icon.? or_else "") != "" ? badge : 0
		head_w[g] = label.width + icon + (label.width > 0 && icon > 0 ? 6 : 0)
		head_h[g] = layout.js_max(label.height, icon)
	}
	for g := G - 1; g >= 0; g -= 1 {
		side_left := group_pad + ins_l[g]
		side_right := group_pad + ins_r[g]
		side_top := (head_h[g] > 0 ? layout.js_max(group_pad, head_h[g] + 12) : group_pad) + ins_t[g]
		side_bottom := group_pad + ins_b[g]
		if head_w[g] > 0 {
			inner := side_left + side_right
			for c := c0[g]; c <= c1[g]; c += 1 {
				inner += col_w[c] + (c < c1[g] ? col_r[c] + gap_x[c] + col_l[c + 1] : 0)
			}
			if head_w[g] + 20 > inner {
				side_right += math.ceil(head_w[g] + 20 - inner)
			}
		}
		ins_l[g] = side_left
		ins_r[g] = side_right
		ins_t[g] = side_top
		ins_b[g] = side_bottom
		col_l[c0[g]] = layout.js_max(col_l[c0[g]], side_left)
		col_r[c1[g]] = layout.js_max(col_r[c1[g]], side_right)
		row_t[r0[g]] = layout.js_max(row_t[r0[g]], side_top)
		row_b[r1[g]] = layout.js_max(row_b[r1[g]], side_bottom)
		p := grid.group_parent[g]
		if p < 0 {
			continue
		}
		if c0[p] == c0[g] {
			ins_l[p] = layout.js_max(ins_l[p], side_left)
		}
		if c1[p] == c1[g] {
			ins_r[p] = layout.js_max(ins_r[p], side_right)
		}
		if r0[p] == r0[g] {
			ins_t[p] = layout.js_max(ins_t[p], side_top)
		}
		if r1[p] == r1[g] {
			ins_b[p] = layout.js_max(ins_b[p], side_bottom)
		}
	}

	big_x := make([]f64, C)
	big_y := make([]f64, R)
	inner_w: f64 = 0
	for c in 0 ..< C {
		big_x[c] = inner_w + col_l[c]
		inner_w = big_x[c] + col_w[c] + col_r[c] + (c < C - 1 ? gap_x[c] : 0)
	}
	inner_h: f64 = 0
	for r in 0 ..< R {
		big_y[r] = inner_h + row_t[r]
		inner_h = big_y[r] + row_h[r] + row_b[r] + (r < R - 1 ? gap_y[r] : 0)
	}
	// What is drawn, which an edge that has to go around a node can push past the grid.
	min_x: f64 = 0
	min_y: f64 = 0
	max_x := inner_w
	max_y := inner_h

	l := Layout {
		nodes    = nodes,
		grid     = grid,
		labels   = labels,
		box_w    = box_w,
		box_h    = box_h,
		node_col = node_col,
		node_row = node_row,
		col_w    = col_w,
		row_h    = row_h,
		c0       = c0,
		c1       = c1,
		r0       = r0,
		r1       = r1,
		ins_l    = ins_l,
		ins_r    = ins_r,
		ins_t    = ins_t,
		ins_b    = ins_b,
		big_x    = big_x,
		big_y    = big_y,
		half     = half,
	}

	edges_out := strings.builder_make()
	labels_out := strings.builder_make()
	// Vertical runs of the edges, to keep group titles out from under them.
	runs := make([dynamic]f64)
	trim_length := shared.marker_trim("arrow_point")
	for k in 0 ..< E {
		edge := model.edges[k]
		a := ends[k * 2]
		b := ends[k * 2 + 1]
		if a < 0 || b < 0 {
			continue
		}
		s := port(&l, a, side_index(edge.lhs_dir), edge.lhs_group)
		e := port(&l, b, side_index(edge.rhs_dir), edge.rhs_group)
		if s.x == e.x && s.y == e.y && s.dx == e.dx {
			// An edge from a side back to the same side: part the two ends so it shows as a loop.
			s.x -= 8 * abs(s.dy)
			s.y -= 8 * abs(s.dx)
			e.x += 8 * abs(s.dy)
			e.y += 8 * abs(s.dx)
		}
		routed := route(s, e)
		if s.wire {
			inject_at(&routed, 0, center_x(&l, a), big_y[node_row[a]] + half)
		}
		if e.wire {
			append(&routed, center_x(&l, b), big_y[node_row[b]] + half)
		}
		points := simplify(routed[:])
		if len(points) < 4 {
			continue
		}
		id := shared.esc_text(strings.concatenate({edge.lhs_id, "-", edge.rhs_id}))
		strings.write_string(&edges_out, `<g class="diagram-edge" data-id="`)
		strings.write_string(&edges_out, id)
		strings.write_string(&edges_out, `"><path d="`)
		strings.write_string(
			&edges_out,
			path_data(
				points,
				edge.lhs_into && !s.wire ? trim_length + s.gap : 0,
				edge.rhs_into && !e.wire ? trim_length + e.gap : 0,
			),
		)
		strings.write_string(&edges_out, `"/>`)
		if edge.lhs_into {
			strings.write_string(&edges_out, shared.marker("arrow_point", s.x + s.dx * s.gap, s.y + s.dy * s.gap, -s.dx, -s.dy, "var(--_l)"))
		}
		if edge.rhs_into {
			strings.write_string(&edges_out, shared.marker("arrow_point", e.x + e.dx * e.gap, e.y + e.dy * e.gap, -e.dx, -e.dy, "var(--_l)"))
		}
		strings.write_string(&edges_out, "</g>")
		best := -1
		best_length: f64 = -1
		flat := -1
		flat_length: f64 = -1
		label := edge_labels[k]
		for i := 0; i < len(points); i += 2 {
			min_x = layout.js_min(min_x, points[i] - 4)
			max_x = layout.js_max(max_x, points[i] + 4)
			min_y = layout.js_min(min_y, points[i + 1] - 4)
			max_y = layout.js_max(max_y, points[i + 1] + 4)
		}
		for i := 0; i + 3 < len(points); i += 2 {
			horizontal := abs(points[i + 1] - points[i + 3]) < 0.01
			length := abs(points[i] - points[i + 2]) + abs(points[i + 1] - points[i + 3])
			if !horizontal {
				append(&runs, points[i], layout.js_min(points[i + 1], points[i + 3]), layout.js_max(points[i + 1], points[i + 3]))
			}
			if length > best_length {
				best = i
				best_length = length
			}
			if horizontal && length > flat_length {
				flat = i
				flat_length = length
			}
		}
		if label.width > 0 {
			at := flat_length >= label.width + 8 ? flat : best
			x := (points[at] + points[at + 2]) / 2
			y := (points[at + 1] + points[at + 3]) / 2
			w := label.width + 8
			upright := abs(points[at] - points[at + 2]) < 0.01
			// On a short run next to a node the label would land on the node, so it moves off to the side.
			for p in ([2]Port{s, e}) {
				if x + w / 2 <= p.x0 || x - w / 2 >= p.x1 || y + label.height / 2 <= p.y0 || y - label.height / 2 >= p.y1 {
					continue
				}
				if upright {
					x = x >= (p.x0 + p.x1) / 2 ? p.x1 + w / 2 + 4 : p.x0 - w / 2 - 4
				} else {
					y = y >= (p.y0 + p.y1) / 2 ? p.y1 + label.height / 2 + 4 : p.y0 - label.height / 2 - 4
				}
			}
			min_x = layout.js_min(min_x, x - w / 2)
			max_x = layout.js_max(max_x, x + w / 2)
			min_y = layout.js_min(min_y, y - label.height / 2)
			max_y = layout.js_max(max_y, y + label.height / 2)
			strings.write_string(&labels_out, shared.edge_label_svg(strings.concatenate({edge.lhs_id, "-", edge.rhs_id}), label, x, y, "", icons))
		}
	}

	clusters := strings.builder_make()
	for g in 0 ..< G {
		group := groups[g]
		x := left(&l, g)
		y := top(&l, g)
		w := right(&l, g) - x
		label := group_labels[g]
		head := strings.builder_make()
		if head_w[g] > 0 {
			// The title starts at the left, or after the edges that come down through that corner.
			band := y + head_h[g] + 12
			crossings := make([dynamic]f64)
			for i := 0; i < len(runs); i += 3 {
				if runs[i + 1] < band && runs[i + 2] > y && runs[i] > x && runs[i] < x + w {
					append(&crossings, runs[i])
				}
			}
			slice.sort(crossings[:])
			append(&crossings, x + w - 4)
			start := x + 10
			for crossing in crossings {
				if crossing - 6 - start >= head_w[g] {
					break
				}
				start = layout.js_max(start, crossing + 6)
			}
			if start + head_w[g] > x + w - 4 {
				start = x + 10
			}
			cy := y + 6 + head_h[g] / 2
			text_x := start
			if icon, ok := group.icon.?; ok && icon != "" {
				strings.write_string(&head, icon_slot(icon, start, cy - badge / 2, badge, icons))
				text_x += badge + 6
			}
			strings.write_string(
				&head,
				shared.label_svg(label, text_x + label.width / 2, cy, ` class="diagram-cluster-label" fill="var(--_m)"`, icons),
			)
		}
		strings.write_string(&clusters, `<g class="diagram-cluster" data-id="`)
		strings.write_string(&clusters, shared.esc_text(group.id))
		strings.write_string(&clusters, `"><rect x="`)
		strings.write_string(&clusters, num(x))
		strings.write_string(&clusters, `" y="`)
		strings.write_string(&clusters, num(y))
		strings.write_string(&clusters, `" width="`)
		strings.write_string(&clusters, num(w))
		strings.write_string(&clusters, `" height="`)
		strings.write_string(&clusters, num(bottom(&l, g) - y))
		strings.write_string(&clusters, `" fill="var(--_a)" fill-opacity="0.5" stroke="var(--_b)"`)
		strings.write_string(&clusters, shared.ROUNDED)
		strings.write_string(&clusters, "/>")
		strings.write_string(&clusters, strings.to_string(head))
		strings.write_string(&clusters, "</g>")
	}

	nodes_out := strings.builder_make()
	glyph := icon_size * 0.5
	text_size := math.max(6, shared.js_round(size * 0.75))
	for i in 0 ..< N {
		node := nodes[i]
		at := strings.concatenate(
			{`data-id="`, shared.esc_text(node.id), `" transform="translate(`, num(center_x(&l, i)), ",", num(big_y[node_row[i]]), `)"`},
		)
		if node.junction {
			strings.write_string(&nodes_out, `<g class="diagram-node diagram-junction" `)
			strings.write_string(&nodes_out, at)
			strings.write_string(&nodes_out, `><circle cy="`)
			strings.write_string(&nodes_out, num(half))
			strings.write_string(&nodes_out, `" r="3" fill="var(--_l)"/></g>`)
			continue
		}
		inner := ""
		if icon, ok := node.icon.?; ok && icon != "" {
			inner = icon_slot(icon, -glyph / 2, (icon_size - glyph) / 2, glyph, icons)
		} else if icon_text, has := node.icon_text.?; has && icon_text != "" {
			text := shared.layout_label(icon_text, false, measurer, text_size, icon_size - 8)
			lines := max(1, int(math.floor((icon_size - 4) / (text.line_height != 0 ? text.line_height : 1))))
			inner = shared.label_svg(
				fit(text, icon_size - 8, lines, measurer),
				0,
				half,
				strings.concatenate({` class="diagram-icon-text" font-size="`, shared.js_number(text_size), `"`}),
				icons,
			)
		}
		strings.write_string(&nodes_out, `<g class="diagram-node diagram-service" `)
		strings.write_string(&nodes_out, at)
		strings.write_string(&nodes_out, `><rect x="`)
		strings.write_string(&nodes_out, num(-half))
		strings.write_string(&nodes_out, `" width="`)
		strings.write_string(&nodes_out, num(icon_size))
		strings.write_string(&nodes_out, `" height="`)
		strings.write_string(&nodes_out, num(icon_size))
		strings.write_string(&nodes_out, `" fill="var(--_s)" stroke="var(--_b)"`)
		strings.write_string(&nodes_out, shared.ROUNDED)
		strings.write_string(&nodes_out, "/>")
		strings.write_string(&nodes_out, inner)
		strings.write_string(&nodes_out, shared.label_svg(labels[i], 0, icon_size + LABEL_GAP + labels[i].height / 2, ` class="diagram-label"`, icons))
		strings.write_string(&nodes_out, "</g>")
	}

	title := shared.layout_label(model.title.? or_else "", false, measurer, size, tight ? common.title_room(options) : 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 12 : 0
	width := math.ceil(layout.js_max(max_x - min_x, title.width) + 2 * pad)
	height := math.ceil(max_y - min_y + title_height + 2 * pad)
	ox := shared.js_round((width - (max_x - min_x)) / 2 - min_x)
	oy := shared.js_round(pad + title_height - min_y)
	body := strings.builder_make()
	if strings.builder_len(clusters) > 0 {
		strings.write_string(&body, `<g class="diagram-clusters">`)
		strings.write_string(&body, strings.to_string(clusters))
		strings.write_string(&body, "</g>")
	}
	if strings.builder_len(edges_out) > 0 {
		strings.write_string(&body, `<g class="diagram-edges" fill="none" stroke="var(--_l)" stroke-linecap="round" stroke-linejoin="round">`)
		strings.write_string(&body, strings.to_string(edges_out))
		strings.write_string(&body, "</g>")
	}
	if strings.builder_len(labels_out) > 0 {
		strings.write_string(&body, `<g class="diagram-edge-labels" font-size="`)
		strings.write_string(&body, shared.js_number(small))
		strings.write_string(&body, `">`)
		strings.write_string(&body, strings.to_string(labels_out))
		strings.write_string(&body, "</g>")
	}
	if strings.builder_len(nodes_out) > 0 {
		strings.write_string(&body, `<g class="diagram-nodes">`)
		strings.write_string(&body, strings.to_string(nodes_out))
		strings.write_string(&body, "</g>")
	}
	content := shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`)
	if strings.builder_len(body) > 0 {
		content = strings.concatenate(
			{content, `<g transform="translate(`, shared.js_number(ox), ",", shared.js_number(oy), `)">`, strings.to_string(body), "</g>"},
		)
	}
	svg := shared.svg_document(
		"architecture",
		width,
		height,
		size,
		options,
		{acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""},
		content,
	)
	return {svg, width, height, nil}
}
