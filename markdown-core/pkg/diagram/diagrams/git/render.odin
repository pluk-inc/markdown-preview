// Port of src/diagrams/git/render.ts.
package diagram_git

import "core:math"
import "core:slice"
import "core:strings"
import common "../common"
import shared "../../shared"

@(private = "file")
DOT :: 7
@(private = "file")
STEP :: 44
@(private = "file")
LANE :: 44
// Shorter than a step, so a curve between lanes never runs through a commit on a lane it crosses.
@(private = "file")
CURVE :: 36
@(private = "file")
GAP :: 8
@(private = "file")
LABEL_GAP :: 20
@(private = "file")
TAIL :: 20
@(private = "file")
NOTCH :: 7
@(private = "file")
TAG_GAP :: 6
@(private = "file")
HALF :: math.SQRT_TWO / 2
@(private = "file")
CLASSES := [5]string{"normal", "reverse", "highlight", "merge", "cherry-pick"}

@(private = "file")
View :: struct {
	commit: ^Git_Commit,
	index:  int,
	lane:   int,
	m:      f64,
	label:  Maybe(shared.Label),
	tags:   [dynamic]shared.Label,
}

@(private = "file")
flag :: proc(config: shared.Config, key: string, fallback: bool) -> bool {
	section, _ := shared.yaml_get(config, "gitGraph")
	git, _ := section.(^shared.Yaml_Object)
	if git == nil {
		return fallback
	}
	value, _ := shared.yaml_get(git, key)
	b, ok := value.(bool)
	return ok ? b : fallback
}

@(private = "file")
tag_width :: proc(tag: shared.Label) -> f64 {
	return NOTCH + 4 + tag.width + 6
}

@(private = "file")
symbol :: proc(type: int, x, y: f64, color: string) -> string {
	num :: shared.num
	at := strings.concatenate({`cx="`, num(x), `" cy="`, num(y), `"`})
	if type == HIGHLIGHT {
		return strings.concatenate(
			{`<rect x="`, num(x - DOT - 1), `" y="`, num(y - DOT - 1), `" width="16" height="16" rx="2" fill="`, color, `"/>`},
		)
	}
	if type == MERGE {
		return strings.concatenate(
			{`<circle `, at, ` r="6" fill="var(--_bg)" stroke="`, color, `" stroke-width="2"/><circle `, at, ` r="2.5" fill="`, color, `"/>`},
		)
	}
	dot := strings.concatenate({`<circle `, at, ` r="7" fill="`, color, `"/>`})
	if type == REVERSE {
		return strings.concatenate(
			{
				dot,
				`<path d="M`,
				num(x - 3),
				",",
				num(y - 3),
				"l6,6M",
				num(x - 3),
				",",
				num(y + 3),
				`l6,-6" fill="none" stroke="var(--_bg)" stroke-width="1.5" stroke-linecap="round"/>`,
			},
		)
	}
	if type == CHERRY_PICK {
		return strings.concatenate(
			{
				dot,
				`<path d="M`,
				num(x - 2.6),
				",",
				num(y + 1),
				"L",
				num(x + 0.8),
				",",
				num(y - 4.2),
				"L",
				num(x + 2.6),
				",",
				num(y + 1),
				`" fill="none" stroke="var(--_bg)" stroke-linejoin="round"/>`,
				`<circle cx="`,
				num(x - 2.6),
				`" cy="`,
				num(y + 2.2),
				`" r="1.8" fill="var(--_bg)"/>`,
				`<circle cx="`,
				num(x + 2.6),
				`" cy="`,
				num(y + 2.2),
				`" r="1.8" fill="var(--_bg)"/>`,
			},
		)
	}
	return dot
}

// What the upstream's callback of `turnToFit` captures.
@(private = "file")
Draw :: struct {
	model:   ^Git_Model,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_git :: proc(model: ^Git_Model, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	if model.direction != .LR {
		return draw(model, config, options, model.direction), nil
	}
	d := Draw{model, config, options}
	return common.turn_to_fit(options, proc(data: rawptr, down: bool) -> (shared.Rendered, ^shared.Error) {
			d := (^Draw)(data)
			return draw(d.model, d.config, d.options, down ? .TB : .LR), nil
		}, &d)
}

// The upstream's closures of `draw` share these.
@(private = "file")
Frame :: struct {
	vertical: bool,
	flip:     bool,
	min_x:    f64,
	min_y:    f64,
	max_x:    f64,
	max_y:    f64,
}

@(private = "file")
px :: proc "contextless" (f: ^Frame, m, c: f64) -> f64 {
	return f.vertical ? c : m
}

@(private = "file")
py :: proc "contextless" (f: ^Frame, m, c: f64) -> f64 {
	return f.vertical ? (f.flip ? -m : m) : c
}

@(private = "file")
point :: proc(f: ^Frame, m, c: f64) -> string {
	return strings.concatenate({shared.num(px(f, m, c)), ",", shared.num(py(f, m, c))})
}

@(private = "file")
grow :: proc "contextless" (f: ^Frame, x0, y0, x1, y1: f64) {
	if x0 < f.min_x {
		f.min_x = x0
	}
	if y0 < f.min_y {
		f.min_y = y0
	}
	if x1 > f.max_x {
		f.max_x = x1
	}
	if y1 > f.max_y {
		f.max_y = y1
	}
}

@(private = "file")
draw :: proc(model: ^Git_Model, config: shared.Config, options: shared.Render_Options, direction: Git_Direction) -> shared.Rendered {
	num :: shared.num
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.75)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	pad := options.padding.? or_else 8

	show_branches := flag(config, "showBranches", true)
	show_commit_label := flag(config, "showCommitLabel", true)
	rotate := flag(config, "rotateCommitLabel", true)
	parallel := flag(config, "parallelCommits", false)
	vertical := direction != .LR
	flip := direction == .BT

	lane_of := make(map[string]int)
	for name, index in model.lanes {
		lane_of[name] = index
	}
	lane_count := len(model.lanes)
	medium := shared.js_round(size * 0.875)
	// Mermaid writes branch names, tags, and commit ids as plain text, so tags in them show as written.
	names := make([]shared.Label, lane_count)
	for name, i in model.lanes {
		names[i] = common.plain_label(show_branches ? name : "", measurer, medium, 4000)
	}

	views := make([dynamic]^View)
	by_id := make(map[string]^View)
	sorted := make([]^Git_Commit, len(model.commit_ids))
	for id, i in model.commit_ids {
		sorted[i] = model.commits[id]
	}
	slice.stable_sort_by(sorted, proc(a, b: ^Git_Commit) -> bool {return a.seq < b.seq})
	for commit in sorted {
		labelled := show_commit_label && commit.type != CHERRY_PICK && (commit.type != MERGE || (commit.custom_id.? or_else false))
		view := new(View)
		for tag in commit.tags {
			label := common.plain_label(tag, measurer, small, 4000)
			if len(label.lines) > 0 {
				append(&view.tags, label)
			}
		}
		view.commit = commit
		view.index = len(views)
		view.lane = lane_of[commit.branch] or_else 0
		if labelled {
			view.label = common.plain_label(commit.id, measurer, small, 4000)
		}
		append(&views, view)
		by_id[commit.id] = view
	}

	// Room each commit needs: along the main axis on either side, and across it towards the
	// previous lane (`lo`) and the next one (`hi`). Tags sit on one side of a lane and ids on the other.
	half := make([]f64, len(views))
	tag_half := make([]f64, len(views))
	lo := make([]f64, lane_count)
	hi := make([]f64, lane_count)
	for i in 0 ..< lane_count {
		lo[i] = DOT
		hi[i] = DOT
	}
	for view, k in views {
		tags_main: f64 = 0
		tags_cross: f64 = 0
		for tag in view.tags {
			w := tag_width(tag)
			if vertical {
				tags_main = max(tags_main, tag.height)
				tags_cross += w + 4
			} else {
				tags_main = max(tags_main, w)
				tags_cross += tag.height + 3
			}
		}
		label_main: f64 = 0
		label_cross: f64 = 0
		if label, ok := view.label.?; ok && len(label.lines) > 0 {
			if rotate {
				label_cross = 3 + HALF * (label.width + label.height)
			} else {
				label_main = vertical ? label.height : label.width
				label_cross = 6 + (vertical ? label.width : label.height)
			}
		}
		half[k] = max(DOT, tags_main / 2, label_main / 2)
		tag_half[k] = tags_main / 2
		tag_side: f64 = DOT + (len(view.tags) > 0 ? TAG_GAP + tags_cross : 0)
		label_side: f64 = DOT + label_cross
		lane := view.lane
		lo[lane] = max(lo[lane], vertical ? label_side : tag_side)
		hi[lane] = max(hi[lane], vertical ? tag_side : label_side)
	}

	// In a left-to-right graph the tags stand over their commit. A connector that comes down from
	// a lane above joins the commit's lane this far before the commit, clear of the tags, and the
	// commit is placed far enough along to leave room for that.
	lead := make([]f64, len(views))
	if !vertical {
		for view, k in views {
			if tag_half[k] == 0 {
				continue
			}
			for id in view.commit.parents {
				parent := by_id[id] or_else nil
				if parent != nil && parent.lane < view.lane {
					lead[k] = tag_half[k] + 4
				}
			}
		}
	}
	space :: proc(half, lead: []f64, p, k: int) -> f64 {
		return max(STEP, half[p] + half[k] + GAP, lead[k] > 0 ? half[p] + CURVE + lead[k] : 0)
	}

	for view, k in views {
		if !parallel {
			view.m = k == 0 ? 0 : views[k - 1].m + space(half, lead, k - 1, k)
			continue
		}
		// Mermaid's `parallelCommits`: a commit sits one step after its furthest parent, so branches
		// that grow side by side share positions instead of taking turns.
		m: f64 = 0
		for id in view.commit.parents {
			parent := by_id[id] or_else nil
			if parent == nil || parent.index >= k {
				continue
			}
			m = max(m, parent.m + space(half, lead, parent.index, k))
		}
		view.m = m
	}
	end: f64 = 0
	for view in views {
		end = max(end, view.m)
	}

	cross := make([]f64, lane_count)
	for i in 0 ..< lane_count {
		name := names[i]
		reach: f64 = len(name.lines) == 0 ? 0 : vertical ? name.width / 2 + 8 : name.height / 2 + 2
		lo[i] = max(lo[i], reach)
		hi[i] = max(hi[i], reach)
		if i > 0 {
			cross[i] = cross[i - 1] + max(LANE, hi[i - 1] + lo[i] + GAP)
		}
	}

	f := Frame {
		vertical = vertical,
		flip     = flip,
		min_x    = math.inf_f64(1),
		min_y    = math.inf_f64(1),
		max_x    = math.inf_f64(-1),
		max_y    = math.inf_f64(-1),
	}

	branches := strings.builder_make()
	if show_branches {
		for i in 0 ..< lane_count {
			name := names[i]
			color := shared.series_color(i)
			c := cross[i]
			w := name.width + 16
			h := name.height + 4
			from: f64 = len(name.lines) == 0 ? -LABEL_GAP : -LABEL_GAP - (vertical ? h : w)
			cx := px(&f, from + (vertical ? h : w) / 2, c)
			cy := py(&f, from + (vertical ? h : w) / 2, c)
			grow(&f, px(&f, -LABEL_GAP, c), py(&f, -LABEL_GAP, c), px(&f, -LABEL_GAP, c), py(&f, -LABEL_GAP, c))
			grow(&f, px(&f, end + TAIL, c), py(&f, end + TAIL, c), px(&f, end + TAIL, c), py(&f, end + TAIL, c))
			for part in ([?]string {
					`<g class="diagram-branch" data-id="`,
					shared.esc_text(model.lanes[i]),
					`">`,
					`<path class="diagram-lane" d="M`,
					point(&f, -LABEL_GAP, c),
					"L",
					point(&f, end + TAIL, c),
					`" stroke="`,
					color,
					`" stroke-dasharray="2 4"/>`,
				}) {
				strings.write_string(&branches, part)
			}
			if len(name.lines) > 0 {
				grow(&f, cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2)
				ink := shared.series_ink_fill(i)
				for part in ([?]string {
						`<rect x="`,
						num(cx - w / 2),
						`" y="`,
						num(cy - h / 2),
						`" width="`,
						num(w),
						`" height="`,
						num(h),
						`" fill="`,
						color,
						`"`,
						shared.ROUNDED,
						`/>`,
						shared.label_svg(name, cx, cy, strings.concatenate({` class="diagram-label"`, ink != "" ? ink : ` fill="var(--_bg)"`})),
					}) {
					strings.write_string(&branches, part)
				}
			}
			strings.write_string(&branches, "</g>")
		}
	}

	// Positions of the commits on each lane, to tell whether a connector may run along it.
	taken := make([][dynamic]f64, lane_count)
	for view in views {
		append(&taken[view.lane], view.m)
	}
	if parallel {
		for list in taken {
			slice.sort(list[:])
		}
	}
	busy :: proc(taken: [][dynamic]f64, lane: int, from, to: f64) -> bool {
		list := taken[lane]
		low := 0
		high := len(list)
		for low < high {
			mid := (low + high) >> 1
			if list[mid] <= from {
				low = mid + 1
			} else {
				high = mid
			}
		}
		return low < len(list) && list[low] < to
	}

	curves := strings.builder_make()
	lines := strings.builder_make()
	for view in views {
		commit := view.commit
		c2 := cross[view.lane]
		m2 := view.m
		for j in 0 ..< len(commit.parents) {
			parent := by_id[commit.parents[j]] or_else nil
			if parent == nil || parent == view {
				continue
			}
			c1 := cross[parent.lane]
			m1 := parent.m
			if parent.lane == view.lane {
				for part in ([?]string {
						`<path class="diagram-edge" d="M`,
						point(&f, m1, c1),
						"L",
						point(&f, m2, c2),
						`" stroke="`,
						shared.series_color(view.lane),
						`"/>`,
					}) {
					strings.write_string(&lines, part)
				}
				continue
			}
			merged := j > 0 && commit.type == MERGE
			picked := j > 0 && !merged
			d := strings.builder_make()
			strings.write_string(&d, "M")
			strings.write_string(&d, point(&f, m1, c1))
			if m2 <= m1 {
				mid := (m1 + m2) / 2
				for part in ([?]string{"C", point(&f, mid, c1), " ", point(&f, mid, c2), " ", point(&f, m2, c2)}) {
					strings.write_string(&d, part)
				}
			} else if !merged && !busy(taken, view.lane, m1, m2) {
				// Leaves the parent at once and runs along the child's lane.
				s := min(CURVE, m2 - m1)
				for part in ([?]string{"C", point(&f, m1 + s / 2, c1), " ", point(&f, m1 + s / 2, c2), " ", point(&f, m1 + s, c2), "L", point(&f, m2, c2)}) {
					strings.write_string(&d, part)
				}
			} else {
				// Turns in just before the child, or before its tags when it comes from their side.
				to := parent.lane < view.lane && m2 - lead[view.index] > m1 ? m2 - lead[view.index] : m2
				s := min(CURVE, to - m1)
				along := c1
				if !merged || busy(taken, parent.lane, m1, m2) {
					// Neither lane is free to run along. Between two lanes, past the ids of one and before
					// the tags of the next, a strip stays empty, and the connector takes that.
					along = c1 > c2 ? c2 + hi[view.lane] + GAP / 2 : c2 - lo[view.lane] - GAP / 2
					s = min(CURVE, (to - m1) / 2)
					for part in ([?]string{"C", point(&f, m1 + s / 2, c1), " ", point(&f, m1 + s / 2, along), " ", point(&f, m1 + s, along)}) {
						strings.write_string(&d, part)
					}
				}
				for part in ([?]string{"L", point(&f, to - s, along), "C", point(&f, to - s / 2, along), " ", point(&f, to - s / 2, c2), " ", point(&f, to, c2)}) {
					strings.write_string(&d, part)
				}
				if to < m2 {
					strings.write_string(&d, "L")
					strings.write_string(&d, point(&f, m2, c2))
				}
			}
			for part in ([?]string {
					`<path class="diagram-edge`,
					merged ? " diagram-edge-merge" : picked ? " diagram-edge-cherry-pick" : "",
					`" d="`,
					strings.to_string(d),
					`" `,
					`stroke="`,
					shared.series_color(merged ? parent.lane : view.lane),
					`"`,
					picked ? ` stroke-dasharray="4 3"` : "",
					"/>",
				}) {
				strings.write_string(&curves, part)
			}
		}
	}

	commits := strings.builder_make()
	for view in views {
		commit := view.commit
		x := px(&f, view.m, cross[view.lane])
		y := py(&f, view.m, cross[view.lane])
		type := commit.custom_type.? or_else commit.type
		grow(&f, x - DOT - 1, y - DOT - 1, x + DOT + 1, y + DOT + 1)
		// Merges and cherry-picks carry a message Mermaid makes up; only a written one is worth showing.
		written := commit.type < MERGE && commit.message != ""
		body := strings.builder_make()
		if written {
			strings.write_string(&body, "<title>")
			strings.write_string(&body, shared.esc_text(commit.message))
			strings.write_string(&body, "</title>")
		}
		strings.write_string(&body, symbol(type, x, y, shared.series_color(view.lane)))

		if label, ok := view.label.?; ok && len(label.lines) > 0 {
			w := label.width
			h := label.height
			back :: proc(cx, cy, w, h: f64) -> string {
				return strings.concatenate(
					{
						`<rect x="`,
						shared.num(cx - w / 2 - 2),
						`" y="`,
						shared.num(cy - h / 2 + 2),
						`" width="`,
						shared.num(w + 4),
						`" height="`,
						shared.num(h - 4),
						`" rx="3" fill="var(--_bg)"/>`,
					},
				)
			}
			if rotate {
				// The text ends beside the commit and trails back the way the history came.
				k := (HALF * h) / 2
				ax := vertical ? x - DOT - 3 - k : x + 3
				ay := vertical ? y : y + DOT + 3 + k
				reach := HALF * w + k
				grow(&f, ax - reach, flip ? ay - reach : ay - k, ax + k, flip ? ay + k : ay + reach)
				for part in ([?]string {
						`<g class="diagram-commit-label" transform="rotate(`,
						flip ? "45" : "-45",
						" ",
						num(ax),
						" ",
						num(ay),
						`)">`,
						back(ax - w / 2, ay, w, h),
						shared.label_svg(label, ax - w / 2, ay, ""),
						"</g>",
					}) {
					strings.write_string(&body, part)
				}
			} else {
				cx := vertical ? x - DOT - 6 - w / 2 : x
				cy := vertical ? y : y + DOT + 6 + h / 2
				grow(&f, cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2)
				strings.write_string(&body, `<g class="diagram-commit-label">`)
				strings.write_string(&body, back(cx, cy, w, h))
				strings.write_string(&body, shared.label_svg(label, cx, cy, ""))
				strings.write_string(&body, "</g>")
			}
		}

		// Beside the lane the tags form a row; above it they stack, the first one furthest out.
		tags := view.tags[:]
		offset: f64 = DOT + TAG_GAP
		for t := vertical ? 0 : len(tags) - 1; t >= 0 && t < len(tags); t += vertical ? 1 : -1 {
			tag := tags[t]
			w := tag_width(tag)
			h := tag.height
			left := vertical ? x + offset : x - w / 2
			cy := vertical ? y : y - offset - h / 2
			offset += vertical ? w + 4 : h + 3
			grow(&f, left, cy - h / 2, left + w, cy + h / 2)
			for part in ([?]string {
					`<g class="diagram-tag">`,
					`<path d="M`,
					num(left),
					",",
					num(cy),
					"L",
					num(left + NOTCH),
					",",
					num(cy - h / 2),
					"H",
					num(left + w),
					"V",
					num(cy + h / 2),
					"H",
					num(left + NOTCH),
					`Z" fill="var(--_s)" stroke="var(--_b)" stroke-linejoin="round"/>`,
					`<circle cx="`,
					num(left + NOTCH),
					`" cy="`,
					num(cy),
					`" r="1.5" fill="var(--_b)"/>`,
					shared.label_svg(tag, left + NOTCH + 4 + tag.width / 2, cy, ` fill="var(--_fg)"`),
					"</g>",
				}) {
				strings.write_string(&body, part)
			}
		}

		merge := commit.type == MERGE && type != MERGE ? " diagram-commit-merge" : ""
		class := type >= 0 && type < len(CLASSES) ? CLASSES[type] : CLASSES[0]
		for part in ([?]string {
				`<g class="diagram-commit diagram-commit-`,
				class,
				merge,
				`" data-id="`,
				shared.esc_text(commit.id),
				`">`,
				strings.to_string(body),
				"</g>",
			}) {
			strings.write_string(&commits, part)
		}
	}

	if f.min_x > f.max_x {
		grow(&f, 0, 0, 0, 0)
	}
	title := shared.layout_label(model.title.? or_else "", false, measurer, size, 4000, {.Bold})
	title_height := title.height > 0 ? title.height + 16 : 0
	inner := max(f.max_x - f.min_x, title.width)
	width := math.ceil(inner + 2 * pad)
	height := math.ceil(f.max_y - f.min_y + title_height + 2 * pad)
	dx := pad - f.min_x + (inner - (f.max_x - f.min_x)) / 2
	dy := pad + title_height - f.min_y

	content := strings.builder_make()
	strings.write_string(&content, shared.label_svg(title, width / 2, pad + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`))
	strings.write_string(&content, `<g transform="translate(`)
	strings.write_string(&content, num(dx))
	strings.write_string(&content, ",")
	strings.write_string(&content, num(dy))
	strings.write_string(&content, `)">`)
	if strings.builder_len(branches) > 0 {
		strings.write_string(&content, `<g class="diagram-branches" fill="none" font-size="`)
		strings.write_string(&content, shared.js_number(medium))
		strings.write_string(&content, `">`)
		strings.write_string(&content, strings.to_string(branches))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(curves) > 0 || strings.builder_len(lines) > 0 {
		strings.write_string(&content, `<g class="diagram-edges" fill="none" stroke-width="2" stroke-linecap="round">`)
		strings.write_string(&content, strings.to_string(curves))
		strings.write_string(&content, strings.to_string(lines))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(commits) > 0 {
		strings.write_string(&content, `<g class="diagram-commits" font-size="`)
		strings.write_string(&content, shared.js_number(small))
		strings.write_string(&content, `" fill="var(--_m)">`)
		strings.write_string(&content, strings.to_string(commits))
		strings.write_string(&content, "</g>")
	}
	strings.write_string(&content, "</g>")

	return {
		svg = shared.svg_document(
			"gitGraph",
			width,
			height,
			size,
			options,
			{acc_title = model.acc_title.? or_else "", acc_descr = model.acc_descr.? or_else ""},
			strings.to_string(content),
		),
		width = width,
		height = height,
	}
}
