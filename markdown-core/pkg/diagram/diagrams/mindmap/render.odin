// Port of src/diagrams/mindmap/render.ts.
package diagram_mindmap

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

// Indexed by Mermaid's node type. A node without delimiters is text on a line, except the root.
@(private = "file")
SHAPES := [?]string{"", "rounded", "rect", "circle", "cloud", "bang", "hex"}
@(private = "file")
ROOT_SHAPE :: "stadium"

@(private = "file")
GAP_X :: 36
@(private = "file")
GAP_Y :: 8
// Between two subtrees, of which at least one has children of its own.
@(private = "file")
GROUP_GAP :: 18
@(private = "file")
BRANCH_GAP_X :: 52
@(private = "file")
BRANCH_GAP_Y :: 28
@(private = "file")
TEXT_PAD :: 6
@(private = "file")
PILL_PAD :: 12
@(private = "file")
TINT :: 0.22
@(private = "file")
ICON_GAP :: 6
// Running down, each level is set in by this much, and links leave a node this far from its left edge.
@(private = "file")
INDENT :: 28
@(private = "file")
STEM :: 12
@(private = "file")
BEND :: 8
@(private = "file")
ROW_GAP :: 10

// A label with each line starting at `left`, for an outline, where centered lines would look ragged.
@(private = "file")
left_label :: proc(label: shared.Label, left: f64, cy: f64, icons: Maybe(shared.Icon_Resolver)) -> string {
	if len(label.lines) < 2 {
		return shared.label_svg(label, left + label.width / 2, cy, ` class="diagram-label"`, icons)
	}
	out := strings.builder_make()
	top := cy - label.height / 2
	for k in 0 ..< len(label.lines) {
		strings.write_string(
			&out,
			shared.label_svg(shared.label_line(label, k), left + label.widths[k] / 2, top + shared.line_middle(label, k), ` class="diagram-label"`, icons),
		)
	}
	return strings.to_string(out)
}

@(private = "file")
Draw_Args :: struct {
	model:   ^Mindmap_Db,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_mindmap :: proc(model: ^Mindmap_Db, config: shared.Config, options: shared.Render_Options) -> shared.Rendered {
	turned :: proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Draw_Args)(data)
		return draw(a.model, a.config, a.options, down), nil
	}
	args := Draw_Args{model, config, options}
	result, _ := common.turn_to_fit(options, turned, &args)
	return result
}

// `down` draws the map as an outline: the root at the top, and each level set in under its parent.
// It is far narrower than branches spreading to both sides, and as tall as it needs to be.
@(private = "file")
draw :: proc(model: ^Mindmap_Db, config: shared.Config, options: shared.Render_Options, down: bool) -> shared.Rendered {
	size := options.font_size.? or_else 16
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8
	icons := options.icons
	section, _ := shared.yaml_get(config, "mindmap")
	mindmap_config, _ := shared.yaml_record(section)
	max_node_value, _ := shared.yaml_get(mindmap_config, "maxNodeWidth")
	max_node_width, is_number := max_node_value.(f64)
	wrap: f64 = is_number && max_node_width > 0 ? layout.js_min(max_node_width, 2000) : 200
	glyph := size * 1.25

	nodes := model.nodes[:]
	n := len(nodes)
	parent := make([]int, n)
	depth := make([]int, n)
	for i in 0 ..< n {
		for child in nodes[i].children {
			parent[child.id] = i
			depth[child.id] = depth[i] + 1
		}
	}
	// An outline has the width the host gives it, less what its level is set in.
	room := math.INF_F64
	if max_width, ok := options.max_width.?; down && ok && max_width > 0 {
		room = max_width - 2 * pad
	}
	labels := make([]shared.Label, n)
	shapes := make([]string, n)
	w := make([]f64, n)
	h := make([]f64, n)
	dy := make([]f64, n)
	// Where links meet the node, measured down from its top: its middle.
	anchor := make([]f64, n)
	// Whether the host has the node's icon. One it does not have takes no room.
	drawn := make([]bool, n)

	for i in 0 ..< n {
		node := nodes[i]
		icon, has_icon := node.icon.?
		drawn[i] = has_icon && shared.icon_markup(icon) != ""
		fit := layout.js_min(
			wrap,
			layout.js_max(72, room - f64(depth[i]) * INDENT - 2 * TEXT_PAD - (drawn[i] ? glyph + ICON_GAP : 0)),
		)
		labels[i] = shared.layout_label(node.descr, true, measurer, size, fit)
		label := labels[i]
		tw := label.width + (drawn[i] ? glyph + (label.width > 0 ? ICON_GAP : 0) : 0)
		th := layout.js_max(label.height, shared.js_round(size * 1.5))
		shape := SHAPES[node.type]
		if shape == "" && i == 0 {
			shape = ROOT_SHAPE
		}
		// In an outline the root heads a column, and the trunk drops from under its left end. A circle
		// or a cloud would stand wide of that, so the root is a pill there unless it is a box already.
		if down && i == 0 && shape != "rect" && shape != "rounded" {
			shape = ROOT_SHAPE
		}
		shapes[i] = shape
		if shape == "" {
			// A node with no shape of its own is plain text when it ends a branch, and text in a
			// tinted pill when the branch goes on from it, which sets the levels apart.
			pill := len(node.children) > 0
			w[i] = tw + 2 * (pill ? PILL_PAD : TEXT_PAD)
			h[i] = th + (pill ? 6 : 0)
			anchor[i] = h[i] / 2
		} else {
			s := shared.shape_size(shape, tw, th)
			w[i] = s.w
			h[i] = s.h
			dy[i] = s.dy
			anchor[i] = s.h / 2
		}
	}

	// Each subtree takes a band of height `extent`. `rel` is a subtree's offset among its siblings,
	// `own` the node's offset inside its band, and `kids` the offset of its children's bands.
	extent := make([]f64, n)
	rel := make([]f64, n)
	own := make([]f64, n)
	kids := make([]f64, n)
	stacked: f64 = 0

	// Stacks subtrees top to bottom and returns the height at which their parent's anchor belongs.
	Stack :: struct {
		extent, rel, own, anchor: []f64,
		stacked:                  ^f64,
	}
	st := Stack{extent, rel, own, anchor, &stacked}
	stack :: proc(s: Stack, list: []^Mindmap_Node, from: int, to: int, gap: f64) -> f64 {
		y: f64 = 0
		last: f64 = 0
		for k in from ..< to {
			c := list[k].id
			s.rel[c] = y
			grouped := len(list[k].children) > 0 || (k + 1 < to && len(list[k + 1].children) > 0)
			last = grouped ? layout.js_max(gap, GROUP_GAP) : gap
			y += s.extent[c] + last
		}
		s.stacked^ = y - last
		a := list[from].id
		b := list[to - 1].id
		return (s.rel[a] + s.own[a] + s.anchor[a] + s.rel[b] + s.own[b] + s.anchor[b]) / 2
	}

	// Nodes are in depth-first order, so going backwards visits children before their parent.
	for i := n - 1; i > 0; i -= 1 {
		children := nodes[i].children[:]
		if len(children) == 0 {
			extent[i] = h[i]
			continue
		}
		top := stack(st, children, 0, len(children), GAP_Y) - anchor[i]
		low := layout.js_min(0, top)
		extent[i] = layout.js_max(stacked, top + h[i]) - low
		own[i] = top - low
		kids[i] = -low
	}

	x := make([]f64, n)
	y := make([]f64, n)
	band := make([]f64, n)
	side := make([]f64, n)
	// Running down: how far the trunk under each node has been drawn.
	trunk := make([]f64, n)

	if down {
		// Nodes are in depth-first order, which is the order of an outline's rows.
		row: f64 = 0
		for i in 0 ..< n {
			if i > 0 && parent[i] == 0 {
				row += ROW_GAP
			}
			x[i] = f64(depth[i]) * INDENT + w[i] / 2
			y[i] = row
			row += h[i] + ROW_GAP
		}
	} else if n > 0 {
		// The first branches go right and the rest left, split where the two sides are closest in height.
		branches := nodes[0].children[:]
		count := len(branches)
		total: f64 = 0
		for branch in branches {
			total += extent[branch.id]
		}
		split := count
		best := math.INF_F64
		right: f64 = 0
		for k in 1 ..< max(count, 1) {
			right += extent[branches[k - 1].id]
			diff := abs(2 * right - total + f64(2 * k - count) * BRANCH_GAP_Y)
			if diff < best {
				best = diff
				split = k
			}
		}
		for from, to, dir := 0, split, f64(1); from < count; from, to, dir = to, count, -1 {
			middle := stack(st, branches, from, to, BRANCH_GAP_Y)
			for k in from ..< to {
				c := branches[k].id
				band[c] = rel[c] - middle
				side[c] = dir
			}
		}
		y[0] = -h[0] / 2
		for i in 0 ..< n {
			if i > 0 {
				y[i] = band[i] + own[i]
			}
			for child in nodes[i].children {
				c := child.id
				if i > 0 {
					side[c] = side[i]
					band[c] = band[i] + kids[i] + rel[c]
				}
				x[c] = x[i] + side[c] * (w[i] / 2 + (i > 0 ? GAP_X : BRANCH_GAP_X) + w[c] / 2)
			}
		}
	}

	min_x: f64 = 0
	max_x: f64 = 0
	min_y: f64 = 0
	max_y: f64 = 0
	out := strings.builder_make()
	edges := strings.builder_make()
	body := strings.builder_make()
	color := ""
	flush :: proc(out, edges, body: ^strings.Builder, color: string, section: Maybe(int)) {
		if strings.builder_len(body^) == 0 {
			return
		}
		strings.write_string(out, `<g class="diagram-branch diagram-section-`)
		strings.write_string(out, shared.js_int(section.? or_else 0))
		strings.write_string(out, `"><g class="diagram-edges" fill="none" stroke="`)
		strings.write_string(out, color)
		strings.write_string(out, `" stroke-width="1.5">`)
		strings.write_string(out, strings.to_string(edges^))
		strings.write_string(out, "</g>")
		strings.write_string(out, strings.to_string(body^))
		strings.write_string(out, "</g>")
		strings.builder_reset(edges)
		strings.builder_reset(body)
	}

	// The root is drawn last, on top of the links that leave it.
	for k := 1; k <= n; k += 1 {
		i := k % n
		node := nodes[i]
		shape := shapes[i]
		label := labels[i]
		cx := x[i]
		top := y[i]
		min_x = layout.js_min(min_x, cx - w[i] / 2)
		max_x = layout.js_max(max_x, cx + w[i] / 2)
		min_y = layout.js_min(min_y, top)
		max_y = layout.js_max(max_y, top + h[i])

		if i == 0 || parent[i] == 0 {
			flush(&out, &edges, &body, color, nodes[k - 1].section)
		}
		if i > 0 && down {
			if parent[i] == 0 {
				color = shared.series_color(node.section.? or_else 0)
			}
			p := parent[i]
			// The link drops from under its parent and turns in to the node's left. It starts where
			// the link to the sibling above turned in, so each stretch of a shared trunk has one color.
			// Under the root's rounded end, the trunk starts where that end has come down to the bottom.
			stem: f64 = p == 0 ? layout.js_min(layout.js_max(STEM, h[0] / 2), INDENT - BEND) : STEM
			x1 := x[p] - w[p] / 2 + layout.js_min(stem, w[p] / 2)
			y1 := layout.js_or(trunk[p], y[p] + h[p])
			left := cx - w[i] / 2
			x2 := left + (shape != "" ? shared.shape_inset(shape, w[i], h[i], 3) : 0)
			y2 := top + anchor[i]
			bend := layout.js_max(0, layout.js_min(layout.js_min(BEND, x2 - x1), y2 - y1))
			// The next link carries on from where this one leaves the trunk, so the trunk has no gap.
			trunk[p] = y2 - bend
			strings.write_string(&edges, `<path class="diagram-edge" d="M`)
			strings.write_string(&edges, shared.num(x1))
			strings.write_byte(&edges, ',')
			strings.write_string(&edges, shared.num(y1))
			strings.write_byte(&edges, 'V')
			strings.write_string(&edges, shared.num(y2 - bend))
			strings.write_byte(&edges, 'Q')
			strings.write_string(&edges, shared.num(x1))
			strings.write_byte(&edges, ',')
			strings.write_string(&edges, shared.num(y2))
			strings.write_byte(&edges, ' ')
			strings.write_string(&edges, shared.num(x1 + bend))
			strings.write_byte(&edges, ',')
			strings.write_string(&edges, shared.num(y2))
			strings.write_byte(&edges, 'H')
			strings.write_string(&edges, shared.num(x2))
			strings.write_string(&edges, `"/>`)
		} else if i > 0 {
			if parent[i] == 0 {
				color = shared.series_color(node.section.? or_else 0)
			}
			p := parent[i]
			dir := side[i]
			from := dir > 0 ? 1 : 3
			x1 := x[p] + dir * (w[p] / 2 - (shapes[p] != "" ? shared.shape_inset(shapes[p], w[p], h[p], from) : 0))
			y1 := y[p] + anchor[p]
			near := cx - (dir * w[i]) / 2
			x2 := near + (shape != "" ? dir * shared.shape_inset(shape, w[i], h[i], 4 - from) : 0)
			y2 := top + anchor[i]
			mid := shared.num((x1 + x2) / 2)
			strings.write_string(&edges, `<path class="diagram-edge" d="M`)
			strings.write_string(&edges, shared.num(x1))
			strings.write_byte(&edges, ',')
			strings.write_string(&edges, shared.num(y1))
			strings.write_byte(&edges, 'C')
			strings.write_string(&edges, mid)
			strings.write_byte(&edges, ',')
			strings.write_string(&edges, shared.num(y1))
			strings.write_byte(&edges, ' ')
			strings.write_string(&edges, mid)
			strings.write_byte(&edges, ',')
			strings.write_string(&edges, shared.num(y2))
			strings.write_byte(&edges, ' ')
			strings.write_string(&edges, shared.num(x2))
			strings.write_byte(&edges, ',')
			strings.write_string(&edges, shared.num(y2))
			strings.write_string(&edges, `"/>`)
		}

		pill := shape == "" && len(node.children) > 0
		// Every node off the root is filled with a tint of its branch's color and outlined in it,
		// whether its shape was given in the source or is the pill of a node that branches.
		// The root is neutral.
		tint := strings.concatenate({` fill="`, color, `" fill-opacity="`, shared.js_number(TINT), `" stroke="`, color, `"`})
		inner := ""
		if shape != "" {
			inner =
				i > 0 ? shared.draw_shape(shape, w[i], h[i], tint, strings.concatenate({` stroke="`, color, `"`})) : shared.draw_shape(shape, w[i], h[i], ` fill="var(--_s)" stroke="var(--_b)"`, ` stroke="var(--_b)"`)
		} else if pill {
			inner = strings.concatenate(
				{
					`<rect x="`,
					shared.num(-w[i] / 2),
					`" y="`,
					shared.num(-h[i] / 2),
					`" width="`,
					shared.num(w[i]),
					`" height="`,
					shared.num(h[i]),
					`" rx="`,
					shared.num(h[i] / 2),
					`"`,
					tint,
					"/>",
				},
			)
		}
		shift: f64 = 0
		if icon, ok := node.icon.?; ok && icon != "" && drawn[i] {
			shift = (glyph + (label.width > 0 ? ICON_GAP : 0)) / 2
			inner = strings.concatenate({inner, common.icon_svg(icon, -shift - label.width / 2, dy[i] - glyph / 2, glyph, icons)})
		}
		kind := shape != "" ? shape : (pill ? "branch" : "text")
		group := strings.concatenate(
			{
				`<g class="diagram-node diagram-shape-`,
				kind,
				i > 0 ? "" : " diagram-root",
				shared.class_names(node.class.? or_else ""),
				`" data-id="`,
				shared.esc_text(node.node_id),
				`" transform="translate(`,
				shared.num(cx),
				",",
				shared.num(top + h[i] / 2),
				`)">`,
				inner,
				down && shape == "" ? left_label(label, shift - label.width / 2, dy[i], icons) : shared.label_svg(label, shift, dy[i], ` class="diagram-label"`, icons),
				"</g>",
			},
		)
		if i > 0 {
			strings.write_string(&body, group)
		} else {
			strings.write_string(&out, group)
		}
	}

	title := shared.title_label(model.title.? or_else "", measurer, size, common.title_room(options))
	title_height := title.height > 0 ? title.height + 16 : 0
	width := layout.js_max(max_x - min_x, title.width)
	total_width := math.ceil(width + 2 * pad)
	total_height := math.ceil(max_y - min_y + title_height + 2 * pad)
	content := strings.concatenate(
		{
			shared.label_svg(title, total_width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`),
			`<g transform="translate(`,
			shared.num(pad - min_x + (width - max_x + min_x) / 2),
			",",
			shared.num(pad + title_height - min_y),
			`)">`,
			strings.to_string(out),
			"</g>",
		},
	)

	return {
		svg = shared.svg_document("mindmap", total_width, total_height, size, options, {}, content),
		width = total_width,
		height = total_height,
		links = {},
	}
}
