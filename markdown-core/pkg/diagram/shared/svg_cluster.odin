// Port of src/svg/cluster.ts.
package diagram_shared

import "core:math"
import "core:strings"
import layout "../layout"

// The x of every route point, by its rounded y: the edges that cross a cluster's top border.
//
// A `Map` finds -0 under 0, so the port adds 0 to each key, which makes -0 into 0.
Crossings :: map[f64][dynamic]f64

mark_crossings :: proc(crossings: ^Crossings, route: []f64) {
	for k := 0; k + 1 < len(route); k += 3 {
		key := js_round(route[k + 1]) + 0
		if list, ok := &crossings[key]; ok {
			append(list, route[k])
		} else {
			list := make([dynamic]f64)
			append(&list, route[k])
			crossings[key] = list
		}
	}
}

// Picks where a cluster title sits along the top edge so that edges entering there do not cross it.
cluster_title_x :: proc(c: layout.CNode, width: f64, crossings: Crossings, pad: f64) -> f64 {
	if width == 0 {
		return c.x
	}
	top := c.y - c.h / 2
	left := c.x - c.w / 2
	half := width / 2
	candidates := [3]f64{left + pad - 6 + half, c.x, left + c.w - pad + 6 - half}
	xs, found := crossings[js_round(top) + 0]
	if !found {
		return candidates[0]
	}
	best := candidates[0]
	best_gap: f64 = -1
	for x in candidates {
		gap := math.INF_F64
		for cx in xs {
			if cx > left && cx < left + c.w {
				gap = layout.js_min(gap, abs(cx - x) - half)
			}
		}
		if gap >= 6 {
			return x
		}
		if gap > best_gap + 0.5 {
			best_gap = gap
			best = x
		}
	}
	return best
}

// Whether an edge that enters at the top runs through a title placed at `x`.
title_crossed :: proc(c: layout.CNode, width: f64, x: f64, crossings: Crossings) -> bool {
	if !(width > 0) {
		return false
	}
	xs, found := crossings[js_round(c.y - c.h / 2) + 0]
	if !found {
		return false
	}
	left := c.x - c.w / 2
	for cx in xs {
		if cx > left && cx < left + c.w && abs(cx - x) < width / 2 + 4 {
			return true
		}
	}
	return false
}

// A title that an edge runs through, to be drawn over the edges: the text, on an outline in the
// color of the cluster behind it, so that only the line is seen to stop short of the letters.
// `nodes` and `index` find how many clusters deep the title is, each of which tints the background.
struck_title :: proc(
	label: Label,
	x: f64,
	y: f64,
	attrs: string,
	id: string,
	nodes: []layout.CNode,
	index: int,
	icons: Maybe(Icon_Resolver) = nil,
) -> string {
	depth := 1
	for p := nodes[index].parent; p >= 0 && depth < 8; p = nodes[p].parent {
		depth += 1
	}
	// Each cluster is half its fill over what is behind it.
	fill := strings.concatenate({"color-mix(in srgb,var(--_a) ", num(100 * (1 - math.pow(0.5, f64(depth)))), "%,var(--_bg))"})
	return strings.concatenate(
		{
			`<g class="diagram-cluster-title" data-id="`,
			id,
			`">`,
			label_svg(label, x, y, strings.concatenate({` fill="none" stroke="`, fill, `" stroke-width="5" stroke-linejoin="round"`}), icons),
			label_svg(label, x, y, attrs, icons),
			"</g>",
		},
	)
}
