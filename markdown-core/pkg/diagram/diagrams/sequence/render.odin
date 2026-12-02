// Port of src/diagrams/sequence/render.ts.
package diagram_sequence

import "core:math"
import "core:slice"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

@(private = "file")
Head :: enum u8 {
	None,
	Arrow,
	Cross,
	Open,
	HalfSolid,
	HalfStick,
}

@(private = "file")
Line_Style :: struct {
	dotted:   bool,
	head:     Head,
	// Where the heads are: at the receiver, at the sender only (the reverse arrows), or at both.
	at_start: bool,
	at_end:   bool,
	bottom:   bool,
}

@(private = "file")
STYLES: #sparse[LINETYPE]Maybe(Line_Style)

@(private = "file")
style :: proc "contextless" (type: LINETYPE, dotted: bool, head: Head, ends := 1, bottom := false) {
	STYLES[type] = Line_Style{dotted, head, ends != 1, ends != 0, bottom}
}

@(private = "file", init)
init_styles :: proc "contextless" () {
	style(.SOLID, false, .Arrow)
	style(.DOTTED, true, .Arrow)
	style(.SOLID_CROSS, false, .Cross)
	style(.DOTTED_CROSS, true, .Cross)
	style(.SOLID_OPEN, false, .None)
	style(.DOTTED_OPEN, true, .None)
	style(.SOLID_POINT, false, .Open)
	style(.DOTTED_POINT, true, .Open)
	style(.BIDIRECTIONAL_SOLID, false, .Arrow, 2)
	style(.BIDIRECTIONAL_DOTTED, true, .Arrow, 2)
	for dotted in ([2]bool{false, true}) {
		d: u8 = dotted ? 10 : 0
		style(LINETYPE(u8(LINETYPE.SOLID_TOP) + d), dotted, .HalfSolid)
		style(LINETYPE(u8(LINETYPE.SOLID_BOTTOM) + d), dotted, .HalfSolid, 1, true)
		style(LINETYPE(u8(LINETYPE.STICK_TOP) + d), dotted, .HalfStick)
		style(LINETYPE(u8(LINETYPE.STICK_BOTTOM) + d), dotted, .HalfStick, 1, true)
		style(LINETYPE(u8(LINETYPE.SOLID_ARROW_TOP_REVERSE) + d), dotted, .HalfSolid, 0)
		style(LINETYPE(u8(LINETYPE.SOLID_ARROW_BOTTOM_REVERSE) + d), dotted, .HalfSolid, 0, true)
		style(LINETYPE(u8(LINETYPE.STICK_ARROW_TOP_REVERSE) + d), dotted, .HalfStick, 0)
		style(LINETYPE(u8(LINETYPE.STICK_ARROW_BOTTOM_REVERSE) + d), dotted, .HalfStick, 0, true)
	}
}

@(private = "file")
FRAME_KIND := #partial #sparse[LINETYPE]string {
	.LOOP_START     = "loop",
	.ALT_START      = "alt",
	.OPT_START      = "opt",
	.PAR_START      = "par",
	.PAR_OVER_START = "par",
	.CRITICAL_START = "critical",
	.BREAK_START    = "break",
	.RECT_START     = "rect",
}

@(private = "file")
MSG_PAD :: 12
@(private = "file")
SELF_W :: 28
@(private = "file")
SELF_H :: 22
@(private = "file")
ACT_W :: 10
@(private = "file")
ACT_STEP :: 4
@(private = "file")
ACT_MIN :: 14
@(private = "file")
NOTE_GAP :: 10
@(private = "file")
NOTE_OVER :: 16
@(private = "file")
FRAME_PAD :: 20
@(private = "file")
FRAME_NEST :: 10
@(private = "file")
TAB_H :: 20
@(private = "file")
FRAME_TEXT :: 240
@(private = "file")
BADGE_H :: 16
@(private = "file")
CENTRAL_R :: 4
@(private = "file")
DASH :: ` stroke-dasharray="4 4"`

Numbering :: struct {
	// The number each message line carries, whether or not it is shown. NaN for everything else.
	index:   []f64,
	shown:   []bool,
	// Whether numbers are on after the last statement.
	visible: bool,
}

is_line_message :: proc(type: Maybe(LINETYPE)) -> bool {
	t, ok := type.?
	return ok && STYLES[t] != nil
}

// `n || fallback`: a number that is not 0 or NaN.
@(private = "file")
or_number :: proc(n: Maybe(f64), fallback: f64) -> f64 {
	v, ok := n.?
	return ok && v != 0 && !math.is_nan(v) ? v : fallback
}

// Counts message lines the way Mermaid's renderer does while it draws.
number_messages :: proc(messages: []Seq_Message, always: bool) -> Numbering {
	index := make([]f64, len(messages))
	shown := make([]bool, len(messages))
	current: f64 = 1
	step: f64 = 1
	visible := false
	for &m, i in messages {
		index[i] = math.nan_f64()
		shown[i] = false
		if t, ok := m.type.?; ok && t == .AUTONUMBER {
			spec := m.message.(Seq_Numbering)
			current = or_number(spec.start, current)
			step = or_number(spec.step, step)
			visible = spec.visible
		} else if is_line_message(m.type) {
			index[i] = current
			shown[i] = visible || always
			current = shared.js_round((current + step) * 100) / 100
		}
	}
	return {index, shown, visible}
}

@(private = "file")
Column :: struct {
	id:          string,
	actor:       ^Seq_Actor,
	kind:        string,
	label:       shared.Label,
	size:        Actor_Size,
	x:           f64,
	create_at:   int,
	destroy_at:  int,
	top:         f64,
	life_start:  f64,
	life_end:    f64,
	activations: [dynamic]f64,
}

@(private = "file")
V :: enum u8 {
	Line,
	Self,
	Note,
}

@(private = "file")
View :: struct {
	kind:  V,
	a:     int,
	b:     int,
	label: shared.Label,
	x:     f64,
	w:     f64,
}

@(private = "file")
Frame :: struct {
	kind:           string,
	x0:             f64,
	x1:             f64,
	top:            f64,
	title:          shared.Label,
	tab_w:          f64,
	fill:           string,
	dividers:       [dynamic]int,
	divider_y:      [dynamic]f64,
	divider_labels: [dynamic]shared.Label,
}

@(private = "file")
Box_Run :: struct {
	box:   ^Seq_Box,
	first: int,
	last:  int,
	title: shared.Label,
	grow:  f64,
}

@(private = "file")
NO_LABEL :: shared.Label{}

@(private = "file")
option :: proc(conf: shared.Config, key: string, fallback: f64) -> f64 {
	value, _ := shared.yaml_get(conf, key)
	n, ok := value.(f64)
	return ok && n >= 0 && n <= 2000 ? n : fallback
}

@(private = "file")
half :: proc(x: f64, y: f64, dir: f64, up: f64, stick: bool, color: string) -> string {
	num :: shared.num
	bx := num(x - dir * shared.ARROW)
	if stick {
		return strings.concatenate({`<path class="diagram-marker" d="M`, num(x), ",", num(y), "L", bx, ",", num(y + up * 5), `"/>`})
	}
	return strings.concatenate(
		{`<path class="diagram-marker" d="M`, num(x), ",", num(y), "L", bx, ",", num(y + up * 4.5), "V", num(y), `Z" fill="`, color, `" stroke="none"/>`},
	)
}

// Draws the head whose tip is at (x, y) and points along dir. `up` is the side a half head sits on.
@(private = "file")
head :: proc(type: Head, x: f64, y: f64, dir: f64, up: f64, color: string) -> string {
	num :: shared.num
	switch type {
	case .Arrow:
		return shared.marker("arrow_point", x, y, dir, 0, color)
	case .Cross:
		return shared.marker("arrow_cross", x, y, dir, 0, color)
	case .Open:
		return strings.concatenate(
			{
				`<path class="diagram-marker" d="M`, num(x - dir * shared.ARROW), ",", num(y - 4.5), "L", num(x), ",", num(y), "L",
				num(x - dir * shared.ARROW), ",", num(y + 4.5), `" stroke-linejoin="round"/>`,
			},
		)
	case .HalfSolid:
		return half(x, y, dir, up, false, color)
	case .HalfStick:
		return half(x, y, dir, up, true, color)
	case .None:
		return ""
	}
	return ""
}

@(private = "file")
trim :: proc(type: Head) -> f64 {
	return type == .Arrow ? shared.ARROW - 1 : type == .Cross ? 4 : 0
}

// What the upstream's closure passes to `draw`.
@(private = "file")
Draw_Args :: struct {
	db:      ^Seq_Db,
	config:  shared.Config,
	options: shared.Render_Options,
}

render_sequence :: proc(db: ^Seq_Db, config: shared.Config, options: shared.Render_Options) -> (shared.Rendered, ^shared.Error) {
	tightened :: proc(data: rawptr, tight: bool) -> (shared.Rendered, ^shared.Error) {
		a := (^Draw_Args)(data)
		return draw(a.db, a.config, a.options, tight), nil
	}
	args := Draw_Args{db, config, options}
	return common.tighten(options, tightened, &args)
}

// The upstream's `messageMeasurer` when messages are monospaced: the measurer, with the
// monospace style added to each text it measures.
@(private = "file")
mono_width :: proc(data: rawptr, text: string, size: f64, style: shared.Style) -> f64 {
	return shared.measure((^shared.Text_Measurer)(data)^, text, size, style + {.Mono})
}

// The state of `draw` that its closures share.
@(private = "file")
Drawing :: struct {
	tight:            bool,
	measurer:         shared.Text_Measurer,
	message_measurer: shared.Text_Measurer,
	icons:            Maybe(shared.Icon_Resolver),
	small:            f64,
	tiny:             f64,
	wrap_w:           f64,
	note_pad:         f64,
	note_over:        f64,
	msg_pad:          f64,
	frame_pad:        f64,
	frame_nest:       f64,
	box_pad:          f64,
	messages:         []Seq_Message,
	count:            int,
	numbering:        Numbering,
	cols:             [dynamic]Column,
	last:             int,
	needs:            map[int]f64,
	need_keys:        [dynamic]int,
	views:            []^View,
	sized:            []map[f64]shared.Label,
	runs:             [dynamic]Box_Run,
	gaps:             []f64,
	min_x:            f64,
	max_x:            f64,
	frames:           []^Frame,
	xs:               []f64,
	stack:            [dynamic]^Frame,
	inks:             map[string]Maybe(string),
	activations_out:  [dynamic]string,
	crosses_out:      strings.Builder,
}

@(private = "file")
text :: proc(d: ^Drawing, raw: string, font_size: f64, wrap: bool, width: Maybe(f64) = nil, by: Maybe(shared.Text_Measurer) = nil) -> shared.Label {
	width := width.? or_else d.wrap_w
	by := by.? or_else d.measurer
	label := shared.layout_label(raw, false, by, font_size, d.tight || wrap ? width : math.INF_F64)
	return d.tight ? common.break_label(label, by, layout.js_max(120, width)) : label
}

@(private = "file")
message_text :: proc(d: ^Drawing, raw: string, wrap: bool, width: Maybe(f64) = nil) -> shared.Label {
	return text(d, raw, d.small, wrap, width.? or_else d.wrap_w, d.message_measurer)
}

@(private = "file")
need :: proc(d: ^Drawing, lo, hi: int, width: f64) {
	if lo < 0 || hi > d.last {
		return
	}
	key := lo * len(d.cols) + hi
	known, ok := d.needs[key]
	if !ok {
		append(&d.need_keys, key)
	}
	if (ok ? known : 0) < width {
		d.needs[key] = width
	}
}

@(private = "file")
badge_width :: proc(d: ^Drawing, i: int) -> f64 {
	if !d.numbering.shown[i] {
		return 0
	}
	return layout.js_max(BADGE_H, shared.measure(d.measurer, shared.js_number(d.numbering.index[i]), d.tiny, {}) + 8)
}

@(private = "file")
sized_text :: proc(d: ^Drawing, i: int, room: f64) -> shared.Label {
	if d.sized[i] == nil {
		if room == d.wrap_w {
			return d.views[i].label
		}
		d.sized[i] = make(map[f64]shared.Label)
		d.sized[i][d.wrap_w] = d.views[i].label
	}
	label, ok := d.sized[i][room]
	if !ok {
		label = message_text(d, d.messages[i].message.(string), true, room)
		d.sized[i][room] = label
	}
	return label
}

@(private = "file")
place :: proc(d: ^Drawing) {
	for i in 1 ..= d.last {
		d.cols[i].x = d.cols[i - 1].x + d.gaps[i - 1]
	}
}

@(private = "file")
extend :: proc(d: ^Drawing, x0, x1: f64) {
	if x0 < d.min_x {
		d.min_x = x0
	}
	if x1 > d.max_x {
		d.max_x = x1
	}
}

@(private = "file")
box_edges :: proc(d: ^Drawing, run: Box_Run, box_pad: f64) -> [2]f64 {
	first := &d.cols[run.first]
	last := &d.cols[run.last]
	return {first.x - first.size.w / 2 - box_pad - run.grow, last.x + last.size.w / 2 + box_pad + run.grow}
}

@(private = "file")
END_TYPES :: bit_set[LINETYPE]{.LOOP_END, .ALT_END, .OPT_END, .PAR_END, .CRITICAL_END, .BREAK_END, .RECT_END}

@(private = "file")
DIVIDER_TYPES :: bit_set[LINETYPE]{.ALT_ELSE, .PAR_AND, .CRITICAL_OPTION}

@(private = "file")
type_in :: proc(type: Maybe(LINETYPE), set: bit_set[LINETYPE]) -> bool {
	t, ok := type.?
	return ok && t in set
}

@(private = "file")
type_is :: proc(type: Maybe(LINETYPE), want: LINETYPE) -> bool {
	t, ok := type.?
	return ok && t == want
}

@(private = "file")
layout_columns :: proc(d: ^Drawing) {
	place(d)
	d.min_x = math.INF_F64
	d.max_x = -math.INF_F64
	for &col in d.cols {
		extend(d, col.x - col.size.w / 2, col.x + col.size.w / 2)
	}
	for run in d.runs {
		e := box_edges(d, run, d.box_pad)
		extend(d, e[0], e[1])
	}

	// Horizontal extents of every block, from what it holds.
	open := make([dynamic]^Frame)
	span_all :: proc(d: ^Drawing) -> [2]f64 {
		return d.last < 0 ? {0, 120} : {d.cols[0].x - d.frame_pad, d.cols[d.last].x + d.frame_pad}
	}
	for i in 0 ..< d.count {
		m := &d.messages[i]
		type := m.type
		frame_kind := ""
		if t, ok := type.?; ok {
			frame_kind = FRAME_KIND[t]
		}
		view := d.views[i]
		if frame_kind != "" {
			message, is_text := m.message.(string)
			frame := new(Frame)
			frame^ = {
				kind     = frame_kind,
				x0       = math.INF_F64,
				x1       = -math.INF_F64,
				top      = 0,
				title    = NO_LABEL,
				tab_w    = 0,
				fill     = frame_kind == "rect" && is_text ? message : "",
				dividers = make([dynamic]int),
			}
			append(&frame.dividers, i)
			d.frames[i] = frame
			append(&open, frame)
		} else if type_in(type, DIVIDER_TYPES) {
			if len(open) > 0 {
				append(&open[len(open) - 1].dividers, i)
			}
		} else if type_in(type, END_TYPES) {
			if len(open) == 0 {
				continue
			}
			frame := pop(&open)
			d.frames[i] = frame
			if frame.x0 > frame.x1 {
				s := span_all(d)
				frame.x0, frame.x1 = s[0], s[1]
			}
			if frame.kind != "rect" {
				frame.tab_w = shared.measure(d.measurer, frame.kind, d.tiny, {.Bold}) + 14
				// A block grows to the right to give its texts up to FRAME_TEXT of width before they wrap.
				for k in 0 ..< len(frame.dividers) {
					raw, _ := d.messages[frame.dividers[k]].message.(string)
					tab := k == 0 ? frame.tab_w + 8 : 0
					room := frame.x1 - frame.x0 - 16 - tab
					label := NO_LABEL
					if raw != "" {
						label = text(
							d,
							strings.concatenate({"[", raw, "]"}),
							d.small,
							true,
							layout.js_max(room, d.tight ? layout.js_min(FRAME_TEXT, d.wrap_w) : FRAME_TEXT),
						)
					}
					if label.width > room {
						frame.x1 += label.width - room
					}
					if k == 0 {
						frame.title = label
					} else {
						append(&frame.divider_labels, label)
					}
				}
			}
			extend(d, frame.x0, frame.x1)
			if len(open) > 0 {
				parent := open[len(open) - 1]
				parent.x0 = layout.js_min(parent.x0, frame.x0 - d.frame_nest)
				parent.x1 = layout.js_max(parent.x1, frame.x1 + d.frame_nest)
			}
		} else if view != nil {
			a := &d.cols[view.a]
			b := &d.cols[view.b]
			x0, x1: f64
			if view.kind == .Note {
				if type_is_placement(m.placement, .LEFTOF) {
					view.x = a.x - NOTE_GAP - view.w
				} else if type_is_placement(m.placement, .RIGHTOF) {
					view.x = a.x + NOTE_GAP
				} else if view.a == view.b {
					view.x = a.x - view.w / 2
				} else {
					lo := layout.js_min(a.x, b.x) - d.note_over
					hi := layout.js_max(a.x, b.x) + d.note_over
					if d.tight || m.wrap {
						view.label = text(d, m.message.(string), d.small, true, layout.js_max(d.wrap_w, hi - lo - 2 * d.note_pad))
					}
					view.w = layout.js_max(hi - lo, view.label.width + 2 * d.note_pad)
					view.x = (lo + hi - view.w) / 2
				}
				x0 = view.x
				x1 = view.x + view.w
			} else if view.kind == .Self {
				x0 = a.x
				x1 = a.x + ACT_W + SELF_W + 8 + view.label.width + badge_width(d, i)
			} else {
				x0 = layout.js_min(a.x, b.x)
				x1 = layout.js_max(a.x, b.x)
				if d.tight || m.wrap {
					view.label = sized_text(d, i, layout.js_max(d.wrap_w, x1 - x0 - 2 * d.msg_pad - ACT_W))
				}
				if b.create_at == i {
					if b.x > a.x {
						x1 += b.size.w / 2
					} else {
						x0 -= b.size.w / 2
					}
				}
			}
			extend(d, x0, x1)
			if len(open) > 0 {
				frame := open[len(open) - 1]
				frame.x0 = layout.js_min(frame.x0, x0 - d.frame_pad)
				frame.x1 = layout.js_max(frame.x1, x1 + d.frame_pad)
			}
		}
	}
}

@(private = "file")
type_is_placement :: proc(p: Maybe(PLACEMENT), want: PLACEMENT) -> bool {
	v, ok := p.?
	return ok && v == want
}

// Whether a lifeline runs between two x positions, where text would be struck through.
@(private = "file")
crosses :: proc(d: ^Drawing, x0, x1: f64) -> bool {
	xs := d.xs
	lo := 0
	hi := len(xs)
	for lo < hi {
		mid := (lo + hi) >> 1
		if xs[mid] <= x0 {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo < len(xs) && xs[lo] < x1
}

@(private = "file")
ink_of :: proc(d: ^Drawing, fill: Maybe(string)) -> Maybe(string) {
	f, ok := fill.?
	if !ok || f == "" {
		return nil
	}
	if known, has := d.inks[f]; has {
		return known
	}
	declaration := []string{strings.concatenate({"fill:", f})}
	color := shared.ink(shared.resolve_style(declaration).shape)
	d.inks[f] = color
	return color
}

@(private = "file")
ink_on :: proc(d: ^Drawing, fill: Maybe(string)) -> string {
	color, ok := ink_of(d, fill).?
	return ok && color != "" ? strings.concatenate({` fill="`, color, `"`}) : ""
}

// Prefer the innermost rect's fill, then a containing box's.
@(private = "file")
fill_under :: proc(d: ^Drawing, l, r: f64) -> Maybe(string) {
	for k := len(d.stack) - 1; k >= 0; k -= 1 {
		if d.stack[k].kind == "rect" {
			return d.stack[k].fill
		}
	}
	for run in d.runs {
		e := box_edges(d, run, d.box_pad)
		if l >= e[0] && r <= e[1] {
			return run.box.fill
		}
	}
	return nil
}

@(private = "file")
under :: proc(d: ^Drawing, l, r: f64) -> string {
	return ink_on(d, fill_under(d, l, r))
}

@(private = "file")
backed :: proc(d: ^Drawing, label: shared.Label, cx, cy: f64, frame := false) -> string {
	if label.width == 0 {
		return ""
	}
	num :: shared.num
	l := cx - label.width / 2
	plate := crosses(d, l, l + label.width)
	back := ""
	if plate {
		back = strings.concatenate(
			{
				`<rect x="`, num(l - 3), `" y="`, num(cy - label.height / 2 + 2), `" width="`, num(label.width + 6), `" height="`,
				num(label.height - 4), `" rx="3" fill="var(--_bg)" stroke="none"/>`,
			},
		)
	}
	fill := plate ? "" : under(d, l, l + label.width)
	attrs := fill
	if frame {
		attrs = strings.concatenate({` class="diagram-frame-label"`, fill != "" ? fill : ` fill="var(--_m)"`, ` stroke="none"`})
	}
	return strings.concatenate({back, shared.label_svg(label, cx, cy, attrs, d.icons)})
}

@(private = "file")
left_edge :: proc(col: ^Column, extra := 0) -> f64 {
	return len(col.activations) + extra > 0 ? col.x - ACT_W / 2 : col.x
}

@(private = "file")
right_edge :: proc(col: ^Column, extra := 0) -> f64 {
	depth := len(col.activations) + extra
	return depth > 0 ? col.x + ACT_W / 2 + f64(depth - 1) * ACT_STEP : col.x
}

@(private = "file")
end_activation :: proc(d: ^Drawing, col: ^Column, end: f64) -> f64 {
	num :: shared.num
	start := pop(&col.activations)
	bottom := layout.js_max(end, start + ACT_MIN)
	x := col.x - ACT_W / 2 + f64(len(col.activations)) * ACT_STEP
	extend(d, x, x + ACT_W)
	append(
		&d.activations_out,
		strings.concatenate(
			{
				`<rect class="diagram-activation" data-id="`, shared.esc_text(col.id), `" x="`, num(x), `" y="`, num(start),
				`" width="10" height="`, num(bottom - start), `" rx="2"/>`,
			},
		),
	)
	return bottom
}

// The lifeline of a destroyed participant ends in a cross a little below the message that ends it.
@(private = "file")
destroy :: proc(d: ^Drawing, col: ^Column, line_y: f64) -> f64 {
	num :: shared.num
	cx := col.x
	cy := line_y + 16
	col.life_end = cy
	b := &d.crosses_out
	strings.write_string(b, `<path class="diagram-destroy" data-id="`)
	strings.write_string(b, shared.esc_text(col.id))
	strings.write_string(b, `" d="M`)
	strings.write_string(b, num(cx - 6))
	strings.write_byte(b, ',')
	strings.write_string(b, num(cy - 6))
	strings.write_byte(b, 'L')
	strings.write_string(b, num(cx + 6))
	strings.write_byte(b, ',')
	strings.write_string(b, num(cy + 6))
	strings.write_byte(b, 'M')
	strings.write_string(b, num(cx + 6))
	strings.write_byte(b, ',')
	strings.write_string(b, num(cy - 6))
	strings.write_byte(b, 'L')
	strings.write_string(b, num(cx - 6))
	strings.write_byte(b, ',')
	strings.write_string(b, num(cy + 6))
	strings.write_string(b, `"/>`)
	return cy + 6
}

@(private = "file")
actor_svg :: proc(d: ^Drawing, col: ^Column, top: f64, footer: bool) -> string {
	cls, _ := seq_map_get(&col.actor.properties, "class")
	cls_text, is_text := cls.(string)
	box_fill: Maybe(string)
	if col.actor.box != nil {
		box_fill = col.actor.box.fill
	}
	return strings.concatenate(
		{
			`<g class="diagram-node diagram-actor diagram-actor-`,
			col.kind,
			footer ? " diagram-actor-footer" : "",
			is_text ? shared.class_names(cls_text) : "",
			`" data-id="`,
			shared.esc_text(col.id),
			`">`,
			draw_actor(col.kind, col.x, top, col.size, col.label, d.icons, is_figure(col.kind) ? ink_on(d, box_fill) : ""),
			"</g>",
		},
	)
}

@(private = "file")
badge :: proc(d: ^Drawing, i: int, cx, cy, w: f64) -> string {
	num :: shared.num
	tiny := shared.js_number(d.tiny)
	return strings.concatenate(
		{
			`<g class="diagram-sequence-number"><rect x="`, num(cx - w / 2), `" y="`, num(cy - BADGE_H / 2), `" width="`, num(w),
			`" height="16" rx="8" fill="var(--_l)" stroke="none"/><text x="`, num(cx), `" y="`, num(cy + d.tiny * 0.35),
			`" text-anchor="middle" font-size="`, tiny, `" fill="var(--_bg)" stroke="none">`,
			shared.esc(shared.js_number(d.numbering.index[i])), "</text></g>",
		},
	)
}

@(private = "file")
circle :: proc(cx, cy: f64, color: string) -> string {
	return strings.concatenate(
		{`<circle class="diagram-central" cx="`, shared.num(cx), `" cy="`, shared.num(cy), `" r="4" fill="`, color, `" stroke="none"/>`},
	)
}

@(private = "file")
draw :: proc(
	db: ^Seq_Db,
	config: shared.Config,
	options: shared.Render_Options,
	tight: bool,
	hold: f64 = 0,
	by_need := true,
) -> shared.Rendered {
	num :: shared.num
	section, _ := shared.yaml_get(config, "sequence")
	conf, _ := shared.yaml_record(section)
	size := options.font_size.? or_else 16
	small := shared.js_round(size * 0.875)
	tiny := shared.js_round(size * 0.75)
	measurer := options.measurer.? or_else shared.default_measurer(options.font_family.? or_else "sans-serif", options.font_family_mono.? or_else "monospace")
	monospaced := .Messages in (options.monospace.? or_else {})
	inner_measurer := new(shared.Text_Measurer)
	inner_measurer^ = measurer
	message_measurer := monospaced ? shared.Text_Measurer{width = mono_width, data = inner_measurer, inner = true} : measurer
	icons := options.icons
	pad := options.padding.? or_else 8
	mirror_value, _ := shared.yaml_get(conf, "mirrorActors")
	mirror_bool, mirror_is_bool := mirror_value.(bool)
	mirror := !(mirror_is_bool && mirror_bool == false)
	right_value, _ := shared.yaml_get(conf, "rightAngles")
	right_bool, right_is_bool := right_value.(bool)
	right_angles := right_is_bool && right_bool
	actor_margin := layout.js_min(option(conf, "actorMargin", 40), tight ? 8 : math.INF_F64)
	min_w := layout.js_min(option(conf, "width", 64), tight ? 48 : math.INF_F64)
	min_h := option(conf, "height", shared.js_round(size * 1.5) + 20)
	wrap_w := layout.js_min(
		option(conf, "width", 160),
		tight ? layout.js_max(32, ((options.max_width.? or_else 320) - 2 * pad) / layout.js_max(1, f64(len(db.actor_keys))) - actor_margin - 24) : math.INF_F64,
	)
	// Mermaid's default of 35 corresponds to the port's default gap. Other values move it by the difference.
	msg_gap := layout.js_max(4, 14 + option(conf, "messageMargin", 35) - 35)
	note_pad := layout.js_min(option(conf, "noteMargin", 10), tight ? 6 : math.INF_F64)
	box_pad := layout.js_min(option(conf, "boxMargin", 10), tight ? 6 : math.INF_F64)
	align_value, _ := shared.yaml_get(conf, "messageAlign")
	align_text, _ := align_value.(string)
	align := align_text == "left" ? -1 : align_text == "right" ? 1 : 0

	show_value, _ := shared.yaml_get(conf, "showSequenceNumbers")
	show_bool, show_is_bool := show_value.(bool)
	messages := db.messages[:]
	count := len(messages)
	d := Drawing {
		tight            = tight,
		measurer         = measurer,
		message_measurer = message_measurer,
		icons            = icons,
		small            = small,
		tiny             = tiny,
		wrap_w           = wrap_w,
		note_pad         = note_pad,
		note_over        = tight ? 8 : NOTE_OVER,
		msg_pad          = tight ? 6 : MSG_PAD,
		frame_pad        = tight ? 12 : FRAME_PAD,
		frame_nest       = tight ? 6 : FRAME_NEST,
		box_pad          = box_pad,
		messages         = messages,
		count            = count,
		numbering        = number_messages(messages, show_is_bool && show_bool),
		inks             = make(map[string]Maybe(string)),
		activations_out  = make([dynamic]string),
		crosses_out      = strings.builder_make(),
		stack            = make([dynamic]^Frame),
	}
	msg_pad := d.msg_pad

	used: map[string]bool
	hide_value, _ := shared.yaml_get(conf, "hideUnusedParticipants")
	hide_bool, hide_is_bool := hide_value.(bool)
	hiding := hide_is_bool && hide_bool
	if hiding {
		used = make(map[string]bool)
		for &m in messages {
			if from, ok := m.from.?; ok {
				used[from] = true
			}
			if to, ok := m.to.?; ok {
				used[to] = true
			}
		}
	}

	next_line := make([]int, count + 1)
	next_line[count] = -1
	for i := count - 1; i >= 0; i -= 1 {
		next_line[i] = is_line_message(messages[i].type) ? i : next_line[i + 1]
	}

	d.cols = make([dynamic]Column, 0, len(db.actor_keys))
	col_of := make(map[string]int)
	for id in db.actor_keys {
		actor := db.actors[id]
		if hiding && id not_in used {
			continue
		}
		kind := actor_kind(actor.type)
		label := text(&d, actor.description, size, actor.wrap)
		create_at := -1
		if created, ok := db.created_actors[id]; ok {
			create_at = next_line[min(created, count)]
			if create_at >= 0 && messages[create_at].to != id {
				create_at = -1
			}
		}
		destroy_at := -1
		if destroyed, ok := db.destroyed_actors[id]; ok {
			destroy_at = next_line[min(destroyed, count)]
			if destroy_at >= 0 && messages[destroy_at].to != id && messages[destroy_at].from != id {
				destroy_at = -1
			}
		}
		col_of[id] = len(d.cols)
		append(
			&d.cols,
			Column {
				id = id,
				actor = actor,
				kind = kind,
				label = label,
				size = actor_size(kind, label, min_w, min_h, tight ? 8 : 16),
				x = 0,
				create_at = create_at,
				destroy_at = destroy_at,
				top = 0,
				life_start = 0,
				life_end = -1,
				activations = make([dynamic]f64),
			},
		)
	}
	cols := d.cols[:]
	last := len(cols) - 1
	d.last = last

	// Widths between lifelines. Every message and note says how far apart the lifelines it touches must be.
	d.needs = make(map[int]f64)
	d.need_keys = make([dynamic]int)

	d.views = make([]^View, count)
	d.sized = make([]map[f64]shared.Label, count)
	for i in 0 ..< count {
		m := &messages[i]
		a, b: int
		has_a, has_b: bool
		if from, ok := m.from.?; ok {
			a, has_a = col_of[from]
		}
		if to, ok := m.to.?; ok {
			b, has_b = col_of[to]
		}
		message, is_text := m.message.(string)
		if !has_a || !has_b || !is_text {
			continue
		}
		if type_is(m.type, .NOTE) {
			label := text(&d, message, small, m.wrap)
			w := label.width + 2 * note_pad
			if type_is_placement(m.placement, .LEFTOF) {
				need(&d, a - 1, a, w + 2 * NOTE_GAP + ACT_W)
			} else if type_is_placement(m.placement, .RIGHTOF) {
				need(&d, a, a + 1, w + 2 * NOTE_GAP + ACT_W)
			} else if a == b {
				need(&d, a - 1, a, w / 2 + NOTE_GAP)
				need(&d, a, a + 1, w / 2 + NOTE_GAP)
			} else {
				need(&d, min(a, b), max(a, b), w - 2 * d.note_over)
			}
			d.views[i] = new_clone(View{kind = .Note, a = a, b = b, label = label, x = 0, w = w})
		} else if is_line_message(m.type) {
			label := message_text(&d, message, m.wrap)
			badge := badge_width(&d, i)
			if a == b {
				need(&d, a, a + 1, SELF_W + 8 + label.width + 16 + ACT_W + badge)
				d.views[i] = new_clone(View{kind = .Self, a = a, b = b, label = label})
			} else {
				created: f64 = cols[b].create_at == i ? cols[b].size.w / 2 : 0
				central: f64 = (m.central_connection.? or_else 0) != 0 ? 4 * CENTRAL_R : 0
				need(
					&d,
					min(a, b),
					max(a, b),
					(tight ? layout.js_min(label.width, layout.js_max(16, wrap_w - 16)) : label.width) + 2 * msg_pad + ACT_W + badge + created + central,
				)
				d.views[i] = new_clone(View{kind = .Line, a = a, b = b, label = label})
			}
		}
	}

	d.runs = make([dynamic]Box_Run)
	for i in 0 ..= last {
		box := cols[i].actor.box
		if box == nil {
			continue
		}
		if len(d.runs) > 0 {
			run := &d.runs[len(d.runs) - 1]
			if run.box == box && run.last == i - 1 {
				run.last = i
				continue
			}
		}
		append(&d.runs, Box_Run{box = box, first = i, last = i, title = text(&d, box.name.? or_else "", small, box.wrap), grow = 0})
	}

	d.gaps = make([]f64, max(last, 0))
	gaps := d.gaps
	for i in 0 ..< last {
		left := &cols[i]
		right := &cols[i + 1]
		boxed: f64 = 0
		if left.actor.box != right.actor.box {
			boxed = (left.actor.box != nil ? box_pad : 0) + (right.actor.box != nil ? box_pad : 0)
		}
		gaps[i] = layout.js_max(left.size.w / 2 + right.size.w / 2 + actor_margin + boxed, d.needs[i * len(cols) + i + 1] or_else 0)
	}
	// A message across several lifelines widens each gap it crosses by an equal share of what is missing.
	Span :: struct {
		lo, hi: int,
		width:  f64,
	}
	spans := make([dynamic]Span)
	for key in d.need_keys {
		width := d.needs[key]
		lo := key / len(cols)
		hi := key % len(cols)
		if hi - lo > 1 {
			append(&spans, Span{lo, hi, width})
		}
	}
	slice.stable_sort_by_cmp(spans[:], proc(p, q: Span) -> slice.Ordering {
		x := (p.hi - p.lo) - (q.hi - q.lo)
		if x == 0 {
			x = p.lo - q.lo
		}
		return x < 0 ? .Less : x > 0 ? .Greater : .Equal
	})
	for s in spans {
		total: f64 = 0
		for i in s.lo ..< s.hi {
			total += gaps[i]
		}
		if total >= s.width {
			continue
		}
		share := (s.width - total) / f64(s.hi - s.lo)
		for i in s.lo ..< s.hi {
			gaps[i] += share
		}
	}
	place(&d)
	for &run in d.runs {
		inner := cols[run.last].x + cols[run.last].size.w / 2 - (cols[run.first].x - cols[run.first].size.w / 2)
		run.grow = layout.js_max(0, (run.title.width - inner) / 2)
		if run.grow == 0 {
			continue
		}
		if run.first > 0 {
			gaps[run.first - 1] += run.grow
		}
		if run.last < last {
			gaps[run.last] += run.grow
		}
	}

	d.min_x = math.INF_F64
	d.max_x = -math.INF_F64
	d.frames = make([]^Frame, count)
	layout_columns(&d)

	// Widen gaps only if it reduces message wrapping.
	grown := false
	uneven := false
	if max_width, has_max := options.max_width.?; tight && has_max {
		spare := math.floor(max_width) - math.ceil(d.max_x - d.min_x + 2 * pad) - hold
		stretch := make([]int, len(cols))
		want := make([]f64, len(gaps))
		wrapped := make([dynamic]int)
		lines := 0
		for i := 0; spare > 0 && i < len(d.views); i += 1 {
			view := d.views[i]
			if view == nil || view.kind != .Line {
				continue
			}
			natural := message_text(&d, messages[i].message.(string), false, math.INF_F64)
			if len(view.label.lines) <= len(natural.lines) {
				continue
			}
			append(&wrapped, i)
			lines += len(view.label.lines)
			lo := min(view.a, view.b)
			hi := max(view.a, view.b)
			stretch[lo] += 1
			stretch[hi] -= 1
			short := (natural.width - (cols[hi].x - cols[lo].x - 2 * msg_pad - ACT_W)) / f64(hi - lo)
			for g in lo ..< hi {
				want[g] = layout.js_max(want[g], short)
			}
		}
		active := 0
		crossed := 0
		for i in 0 ..< len(gaps) {
			active += stretch[i]
			stretch[i] = active > 0 ? 1 : 0
			crossed += stretch[i]
		}
		if crossed > 0 {
			before := slice.clone(gaps)
			Spread :: struct {
				stretch: []int,
				want:    []f64,
				spare:   f64,
				crossed: f64,
				missing: f64,
			}
			sp := Spread{stretch, want, spare, f64(crossed), 0}
			even :: proc(sp: ^Spread, g: int) -> f64 {
				return f64(sp.stretch[g]) * sp.spare / sp.crossed
			}
			by_want :: proc(sp: ^Spread, g: int) -> f64 {
				// Allow for rounding error.
				return sp.want[g] * (sp.spare - 0.01) / sp.missing
			}
			spread :: proc(d: ^Drawing, before: []f64, sp: ^Spread, wrapped: []int, share: proc(sp: ^Spread, g: int) -> f64) -> []int {
				for g in 0 ..< len(d.gaps) {
					d.gaps[g] = before[g] + share(sp, g)
				}
				layout_columns(d)
				out := make([]int, len(wrapped))
				for i, k in wrapped {
					out[k] = len(d.views[i].label.lines)
				}
				return out
			}
			sum :: proc(counts: []int) -> int {
				total := 0
				for n in counts {
					total += n
				}
				return total
			}
			counts := spread(&d, before, &sp, wrapped[:], even)
			missing: f64 = 0
			for w in want {
				missing += w
			}
			sp.missing = missing
			// Reducing wrapping requires at least one gap wider than the even split.
			wider := false
			for g in 0 ..< len(gaps) {
				if by_want(&sp, g) > even(&sp, g) {
					wider = true
					break
				}
			}
			if by_need && crossed > 1 && missing > 0 && wider {
				first := counts
				counts = spread(&d, before, &sp, wrapped[:], by_want)
				every := true
				for n, k in counts {
					if n > first[k] {
						every = false
						break
					}
				}
				uneven = sum(counts) < sum(first) && every
				if !uneven {
					counts = spread(&d, before, &sp, wrapped[:], even)
				}
			}
			grown = sum(counts) < lines
			if !grown {
				copy(gaps, before)
				layout_columns(&d)
			}
		}
	}

	// Vertical placement, top to bottom, drawing as it goes.
	box_title_h: f64 = 0
	for run in d.runs {
		box_title_h = layout.js_max(box_title_h, run.title.height)
	}
	box_top: f64 = len(d.runs) > 0 ? box_pad + (box_title_h > 0 ? box_title_h + 4 : 0) : 0
	row_h: f64 = 0
	for &col in cols {
		if col.create_at < 0 {
			row_h = layout.js_max(row_h, col.size.h)
		}
	}
	head_bottom := box_top + row_h
	for &col in cols {
		col.top = head_bottom - col.size.h
		col.life_start = head_bottom
	}

	d.xs = make([]f64, len(cols))
	for &col, i in cols {
		d.xs[i] = col.x
	}

	// Shaded blocks and activations close from the inside out. They are written in reverse, so that
	// the inner ones end up on top.
	rects_out := make([dynamic]string)
	frames_out := strings.builder_make()
	edges_out := strings.builder_make()
	labels_out := strings.builder_make()
	notes_out := strings.builder_make()
	actors_out := strings.builder_make()

	y := head_bottom + 6
	for i in 0 ..< count {
		m := &messages[i]
		type := m.type
		view := d.views[i]
		frame := d.frames[i]

		if type_is(type, .ACTIVE_START) {
			if from, ok := m.from.?; ok {
				if col, has := col_of[from]; has {
					append(&cols[col].activations, y)
				}
			}
		} else if type_is(type, .ACTIVE_END) {
			if from, ok := m.from.?; ok {
				if col, has := col_of[from]; has && len(cols[col].activations) > 0 {
					y = layout.js_max(y, end_activation(&d, &cols[col], y))
				}
			}
		} else if frame != nil && frame.dividers[0] == i {
			append(&d.stack, frame)
			if frame.kind == "rect" {
				frame.top = y + 8
				y = frame.top
			} else {
				frame.top = y + 12
				y = frame.top + layout.js_max(TAB_H, frame.title.height + 2)
			}
		} else if frame != nil {
			pop(&d.stack)
			bottom := y + 12
			x := num(frame.x0)
			w := num(frame.x1 - frame.x0)
			if frame.kind == "rect" {
				fill := ""
				if frame.fill != "" {
					fill = shared.resolve_style([]string{strings.concatenate({"fill:", frame.fill})}).shape
				}
				append(
					&rects_out,
					strings.concatenate(
						{
							`<rect class="diagram-rect" x="`, x, `" y="`, num(frame.top), `" width="`, w, `" height="`, num(bottom - frame.top), `"`,
							shared.rounded(strings.concatenate({fill != "" ? "" : ` fill-opacity="0.5"`, fill})), "/>",
						},
					),
				)
			} else {
				inner := strings.builder_make()
				strings.write_string(&inner, `<rect x="`)
				strings.write_string(&inner, x)
				strings.write_string(&inner, `" y="`)
				strings.write_string(&inner, num(frame.top))
				strings.write_string(&inner, `" width="`)
				strings.write_string(&inner, w)
				strings.write_string(&inner, `" height="`)
				strings.write_string(&inner, num(bottom - frame.top))
				strings.write_string(&inner, `" fill="none"`)
				strings.write_string(&inner, shared.ROUNDED)
				strings.write_string(&inner, "/>")
				for k in 0 ..< len(frame.divider_y) {
					dy := frame.divider_y[k]
					label := k < len(frame.divider_labels) ? frame.divider_labels[k] : NO_LABEL
					strings.write_string(&inner, `<path d="M`)
					strings.write_string(&inner, x)
					strings.write_byte(&inner, ',')
					strings.write_string(&inner, num(dy))
					strings.write_byte(&inner, 'H')
					strings.write_string(&inner, num(frame.x1))
					strings.write_byte(&inner, '"')
					strings.write_string(&inner, DASH)
					strings.write_string(&inner, "/>")
					strings.write_string(&inner, backed(&d, label, frame.x0 + 8 + label.width / 2, dy + 2 + label.height / 2, true))
				}
				strings.write_string(&inner, `<rect x="`)
				strings.write_string(&inner, x)
				strings.write_string(&inner, `" y="`)
				strings.write_string(&inner, num(frame.top))
				strings.write_string(&inner, `" width="`)
				strings.write_string(&inner, num(frame.tab_w))
				strings.write_string(&inner, `" height="20" fill="var(--_s)"`)
				strings.write_string(&inner, shared.ROUNDED)
				strings.write_string(&inner, "/>")
				strings.write_string(&inner, `<text class="diagram-frame-kind" x="`)
				strings.write_string(&inner, num(frame.x0 + frame.tab_w / 2))
				strings.write_string(&inner, `" y="`)
				strings.write_string(&inner, num(frame.top + TAB_H / 2 + tiny * 0.35))
				strings.write_string(&inner, `" text-anchor="middle" font-size="`)
				strings.write_string(&inner, shared.js_number(tiny))
				strings.write_string(&inner, `" font-weight="var(--_hw)" fill="var(--_m)" stroke="none">`)
				strings.write_string(&inner, frame.kind)
				strings.write_string(&inner, "</text>")
				strings.write_string(
					&inner,
					backed(
						&d,
						frame.title,
						frame.x0 + frame.tab_w + 8 + frame.title.width / 2,
						frame.top + layout.js_max(TAB_H, frame.title.height) / 2,
						true,
					),
				)
				strings.write_string(&frames_out, `<g class="diagram-frame diagram-frame-`)
				strings.write_string(&frames_out, frame.kind)
				strings.write_string(&frames_out, `">`)
				strings.write_string(&frames_out, strings.to_string(inner))
				strings.write_string(&frames_out, "</g>")
			}
			y = bottom
		} else if type_in(type, DIVIDER_TYPES) {
			if len(d.stack) > 0 {
				current := d.stack[len(d.stack) - 1]
				label := len(current.divider_y) < len(current.divider_labels) ? current.divider_labels[len(current.divider_y)] : NO_LABEL
				append(&current.divider_y, y + 12)
				y += 12 + (label.height > 0 ? label.height : 0)
			}
		} else if view != nil && view.kind == .Note {
			a := &cols[view.a]
			h := view.label.height + 2 * layout.js_max(4, note_pad - 4)
			top := y + 10
			x := view.x
			if type_is_placement(m.placement, .RIGHTOF) {
				x += right_edge(a) - a.x
			} else if type_is_placement(m.placement, .LEFTOF) {
				x += left_edge(a) - a.x
			}
			extend(&d, x, x + view.w)
			strings.write_string(&notes_out, `<g class="diagram-note" data-id="i`)
			strings.write_string(&notes_out, shared.esc_text(m.id))
			strings.write_string(&notes_out, `"><rect x="`)
			strings.write_string(&notes_out, num(x))
			strings.write_string(&notes_out, `" y="`)
			strings.write_string(&notes_out, num(top))
			strings.write_string(&notes_out, `" width="`)
			strings.write_string(&notes_out, num(view.w))
			strings.write_string(&notes_out, `" height="`)
			strings.write_string(&notes_out, num(h))
			strings.write_byte(&notes_out, '"')
			strings.write_string(&notes_out, shared.ROUNDED)
			strings.write_string(&notes_out, "/>")
			strings.write_string(
				&notes_out,
				shared.label_svg(view.label, x + view.w / 2, top + h / 2, ` class="diagram-label" stroke="none" fill="var(--_fg)"`, icons),
			)
			strings.write_string(&notes_out, "</g>")
			y = top + h
		} else if view != nil {
			st := STYLES[type.?].?
			a := &cols[view.a]
			b := &cols[view.b]
			label := view.label
			bw := badge_width(&d, i)
			// The activation a `+` starts belongs to this message, so the arrow stops at its edge.
			starting := 0
			for k in i + 1 ..< count {
				t := messages[k].type
				if type_is(t, .ACTIVE_START) {
					if messages[k].from == m.to {
						starting += 1
					}
				} else if !type_is(t, .ACTIVE_END) && !type_is(t, .CENTRAL_CONNECTION) && !type_is(t, .CENTRAL_CONNECTION_REVERSE) {
					break
				}
			}
			up: f64 = st.bottom ? 1 : -1
			attrs := st.dotted ? DASH : ""
			cc := m.central_connection.? or_else 0
			circle_to := cc == int(LINETYPE.CENTRAL_CONNECTION) || cc == int(LINETYPE.CENTRAL_CONNECTION_DUAL)
			circle_from := cc == int(LINETYPE.CENTRAL_CONNECTION_REVERSE) || cc == int(LINETYPE.CENTRAL_CONNECTION_DUAL)
			line: Maybe(string)
			color := "var(--_l)"
			tail_at_end := st.at_start && !st.at_end
			head_trim := trim(st.head)
			inner := ""
			line_y: f64

			if view.kind == .Self {
				top := y + msg_gap + layout.js_max(0, (label.height - SELF_H) / 2)
				bottom := top + SELF_H
				x0 := circle_from ? a.x + CENTRAL_R : right_edge(a)
				x1 := circle_to ? a.x + CENTRAL_R : right_edge(a, starting)
				out := layout.js_max(x0, x1) + SELF_W + bw / 2
				line = ink_of(&d, fill_under(&d, a.x, out))
				color = line.? or_else color
				if circle_from {
					inner = strings.concatenate({inner, circle(a.x, top, color)})
				}
				if circle_to {
					inner = strings.concatenate({inner, circle(a.x, bottom, color)})
				}
				if bw > 0 {
					inner = strings.concatenate({inner, badge(&d, i, tail_at_end ? x1 : x0, tail_at_end ? bottom : top, bw)})
					if tail_at_end {
						x1 += bw / 2
					} else {
						x0 += bw / 2
					}
				}
				// The loop leaves to the right and comes back heading left, which turns a half head over.
				heads := strings.concatenate(
					{st.at_start ? head(st.head, x0, top, -1, up, color) : "", st.at_end ? head(st.head, x1, bottom, -1, -up, color) : ""},
				)
				from := num(x0 + (st.at_start ? head_trim : 0))
				to := num(x1 + (st.at_end ? head_trim : 0))
				path: string
				if right_angles {
					path = strings.concatenate({"M", from, ",", num(top), "H", num(out), "V", num(bottom), "H", to})
				} else {
					path = strings.concatenate(
						{
							"M", from, ",", num(top), "H", num(out - 6), "A6,6 0 0 1 ", num(out), ",", num(top + 6), "V", num(bottom - 6),
							"A6,6 0 0 1 ", num(out - 6), ",", num(bottom), "H", to,
						},
					)
				}
				inner = strings.concatenate({`<path d="`, path, `"`, attrs, "/>", heads, inner})
				extend(&d, a.x, out + 8 + label.width)
				if label.width > 0 {
					strings.write_string(&labels_out, `<g class="diagram-edge-label" data-id="i`)
					strings.write_string(&labels_out, shared.esc_text(m.id))
					strings.write_string(&labels_out, `">`)
					strings.write_string(
						&labels_out,
						shared.label_svg(label, out + 8 + label.width / 2, (top + bottom) / 2, under(&d, out + 8, out + 8 + label.width), icons),
					)
					strings.write_string(&labels_out, "</g>")
				}
				// A label taller than the loop reaches below it, so the next row starts under the label.
				line_y = layout.js_max(bottom, (top + bottom) / 2 + label.height / 2)
			} else {
				dir: f64 = b.x > a.x ? 1 : -1
				creating := b.create_at == i
				line = ink_of(&d, fill_under(&d, layout.js_min(a.x, b.x), layout.js_max(a.x, b.x)))
				color = line.? or_else color
				line_y =
					y +
					msg_gap +
					layout.js_max(label.height > 0 ? label.height + 2 : 6, creating ? b.size.h / 2 - msg_gap + 6 : 0)
				x0 := dir > 0 ? right_edge(a) : left_edge(a)
				x1 := dir > 0 ? left_edge(b, starting) : right_edge(b, starting)
				if creating {
					b.top = line_y - b.size.h / 2
					b.life_start = b.top + b.size.h
					x1 = b.x - dir * (is_figure(b.kind) ? 18 : b.size.w / 2 + 1)
				}
				if circle_from {
					inner = strings.concatenate({inner, circle(a.x, line_y, color)})
					x0 = a.x + dir * CENTRAL_R
				}
				if circle_to {
					inner = strings.concatenate({inner, circle(b.x, line_y, color)})
					x1 = b.x - dir * CENTRAL_R
				}
				if bw > 0 {
					// The number sits on the lifeline at the tail of the arrow, past a connection circle if there is one.
					if tail_at_end {
						cx := circle_to ? x1 - dir * (bw / 2 + 2) : x1
						inner = strings.concatenate({inner, badge(&d, i, cx, line_y, bw)})
						x1 = cx - (dir * bw) / 2
					} else {
						cx := circle_from ? x0 + dir * (bw / 2 + 2) : x0
						inner = strings.concatenate({inner, badge(&d, i, cx, line_y, bw)})
						x0 = cx + (dir * bw) / 2
					}
				}
				heads := strings.concatenate(
					{
						st.at_start ? head(st.head, x0, line_y, -dir, up * dir, color) : "",
						st.at_end ? head(st.head, x1, line_y, dir, up * dir, color) : "",
					},
				)
				from := x0 + (st.at_start ? dir * head_trim : 0)
				to := x1 - (st.at_end ? dir * head_trim : 0)
				inner = strings.concatenate({`<path d="M`, num(from), ",", num(line_y), "H", num(to), `"`, attrs, "/>", heads, inner})
				if label.width > 0 {
					l := layout.js_min(x0, x1)
					r := layout.js_max(x0, x1)
					cx := align < 0 ? l + msg_pad + label.width / 2 : align > 0 ? r - msg_pad - label.width / 2 : (l + r) / 2
					extend(&d, cx - label.width / 2, cx + label.width / 2)
					strings.write_string(&labels_out, `<g class="diagram-edge-label" data-id="i`)
					strings.write_string(&labels_out, shared.esc_text(m.id))
					strings.write_string(&labels_out, `">`)
					strings.write_string(&labels_out, backed(&d, label, cx, line_y - 4 - label.height / 2))
					strings.write_string(&labels_out, "</g>")
				}
				if creating {
					y = line_y + b.size.h / 2 - 6
				}
			}
			strings.write_string(&edges_out, `<g class="diagram-edge diagram-message" data-id="i`)
			strings.write_string(&edges_out, shared.esc_text(m.id))
			strings.write_byte(&edges_out, '"')
			if l, ok := line.?; ok && l != "" {
				strings.write_string(&edges_out, ` stroke="`)
				strings.write_string(&edges_out, l)
				strings.write_byte(&edges_out, '"')
			}
			strings.write_byte(&edges_out, '>')
			strings.write_string(&edges_out, inner)
			strings.write_string(&edges_out, "</g>")
			y = layout.js_max(y, line_y)
			if a.destroy_at == i {
				y = layout.js_max(y, destroy(&d, a, line_y))
			}
			if b.destroy_at == i && b != a {
				y = layout.js_max(y, destroy(&d, b, line_y))
			}
		}
	}

	y += 20
	for &col in cols {
		for len(col.activations) > 0 {
			end_activation(&d, &col, y)
		}
	}
	bottom := y
	if mirror {
		foot_h: f64 = 0
		for &col in cols {
			if col.life_end >= 0 {
				continue
			}
			foot_h = layout.js_max(foot_h, col.size.h)
			strings.write_string(&actors_out, actor_svg(&d, &col, y, true))
		}
		bottom = y + foot_h
	}
	lifelines := strings.builder_make()
	for &col in cols {
		strings.write_string(&actors_out, actor_svg(&d, &col, col.top, false))
		end := col.life_end >= 0 ? col.life_end : y
		if end > col.life_start {
			strings.write_string(&lifelines, `<path class="diagram-lifeline" data-id="`)
			strings.write_string(&lifelines, shared.esc_text(col.id))
			strings.write_string(&lifelines, `" d="M`)
			strings.write_string(&lifelines, num(col.x))
			strings.write_byte(&lifelines, ',')
			strings.write_string(&lifelines, num(col.life_start))
			strings.write_byte(&lifelines, 'V')
			strings.write_string(&lifelines, num(end))
			strings.write_string(&lifelines, `"/>`)
		}
	}

	boxes_out := strings.builder_make()
	for run in d.runs {
		e := box_edges(&d, run, box_pad)
		x0, x1 := e[0], e[1]
		fill := run.box.fill == "transparent" ? "" : shared.resolve_style([]string{strings.concatenate({"fill:", run.box.fill})}).shape
		strings.write_string(&boxes_out, `<g class="diagram-cluster diagram-box"`)
		if name, ok := run.box.name.?; ok && name != "" {
			strings.write_string(&boxes_out, ` data-id="`)
			strings.write_string(&boxes_out, shared.esc_text(name))
			strings.write_byte(&boxes_out, '"')
		}
		strings.write_string(&boxes_out, `><rect x="`)
		strings.write_string(&boxes_out, num(x0))
		strings.write_string(&boxes_out, `" y="0" width="`)
		strings.write_string(&boxes_out, num(x1 - x0))
		strings.write_string(&boxes_out, `" height="`)
		strings.write_string(&boxes_out, num(bottom + box_pad))
		strings.write_string(&boxes_out, `" fill="var(--_a)" stroke="var(--_b)"`)
		strings.write_string(&boxes_out, shared.rounded(strings.concatenate({fill != "" ? "" : ` fill-opacity="0.5"`, fill})))
		strings.write_string(&boxes_out, "/>")
		ink := ink_on(&d, run.box.fill)
		strings.write_string(
			&boxes_out,
			shared.label_svg(
				run.title,
				(x0 + x1) / 2,
				box_pad / 2 + 2 + run.title.height / 2,
				strings.concatenate({` class="diagram-cluster-label"`, ink != "" ? ink : ` fill="var(--_m)"`}),
				icons,
			),
		)
		strings.write_string(&boxes_out, "</g>")
	}
	if len(d.runs) > 0 {
		bottom += box_pad
	}

	min_y: f64 = 0
	title_out := ""
	room := common.title_room(options)
	plain_title := shared.title_label(db.title.? or_else "", measurer, size, tight ? room : math.INF_F64)
	title := tight ? common.break_label(plain_title, measurer, layout.js_max(120, room)) : plain_title
	if d.min_x > d.max_x {
		extend(&d, 0, layout.js_max(title.width, 40))
	}
	if title.width > 0 {
		cx := (d.min_x + d.max_x) / 2
		extend(&d, cx - title.width / 2, cx + title.width / 2)
		min_y = -title.height - 12
		title_out = shared.label_svg(title, cx, min_y + title.height / 2, ` class="diagram-title" font-weight="var(--_tw)"`, icons)
	}

	width := math.ceil(d.max_x - d.min_x + 2 * pad)
	// Retry with equal shares or room for activation notes and rounding.
	if max_width, ok := options.max_width.?; grown && ok && width > max_width {
		return draw(db, config, options, tight, uneven ? hold : hold > 0 ? math.INF_F64 : width - math.floor(max_width), false)
	}
	height := math.ceil(bottom - min_y + 2 * pad)

	join_reversed :: proc(parts: [dynamic]string) -> string {
		b := strings.builder_make()
		for i := len(parts) - 1; i >= 0; i -= 1 {
			strings.write_string(&b, parts[i])
		}
		return strings.to_string(b)
	}
	content := strings.builder_make()
	strings.write_string(&content, `<g transform="translate(`)
	strings.write_string(&content, num(pad - d.min_x))
	strings.write_byte(&content, ',')
	strings.write_string(&content, num(pad - min_y))
	strings.write_string(&content, `)">`)
	strings.write_string(&content, title_out)
	small_text := shared.js_number(small)
	if strings.builder_len(boxes_out) > 0 {
		strings.write_string(&content, `<g class="diagram-boxes" font-size="`)
		strings.write_string(&content, small_text)
		strings.write_string(&content, `">`)
		strings.write_string(&content, strings.to_string(boxes_out))
		strings.write_string(&content, "</g>")
	}
	if len(rects_out) > 0 {
		strings.write_string(&content, `<g class="diagram-rects" fill="var(--_a)">`)
		strings.write_string(&content, join_reversed(rects_out))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(lifelines) > 0 {
		strings.write_string(&content, `<g class="diagram-lifelines" fill="none" stroke="var(--_b)">`)
		strings.write_string(&content, strings.to_string(lifelines))
		strings.write_string(&content, "</g>")
	}
	if len(d.activations_out) > 0 {
		strings.write_string(&content, `<g class="diagram-activations" fill="var(--_s)" stroke="var(--_b)">`)
		strings.write_string(&content, join_reversed(d.activations_out))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(frames_out) > 0 {
		strings.write_string(&content, `<g class="diagram-frames" font-size="`)
		strings.write_string(&content, small_text)
		strings.write_string(&content, `" stroke="var(--_b)">`)
		strings.write_string(&content, strings.to_string(frames_out))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(edges_out) > 0 {
		strings.write_string(&content, `<g class="diagram-edges" fill="none" stroke="var(--_l)" stroke-linecap="round">`)
		strings.write_string(&content, strings.to_string(edges_out))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(d.crosses_out) > 0 {
		strings.write_string(&content, `<g class="diagram-destroys" fill="none" stroke="var(--_l)" stroke-width="1.5" stroke-linecap="round">`)
		strings.write_string(&content, strings.to_string(d.crosses_out))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(labels_out) > 0 {
		strings.write_string(&content, `<g class="diagram-edge-labels" font-size="`)
		strings.write_string(&content, small_text)
		strings.write_byte(&content, '"')
		if monospaced {
			strings.write_string(&content, ` font-family="`)
			strings.write_string(&content, shared.FONT_MONO)
			strings.write_byte(&content, '"')
		}
		strings.write_byte(&content, '>')
		strings.write_string(&content, strings.to_string(labels_out))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(notes_out) > 0 {
		strings.write_string(&content, `<g class="diagram-notes" font-size="`)
		strings.write_string(&content, small_text)
		strings.write_string(&content, `" fill="var(--_a)" stroke="var(--_b)">`)
		strings.write_string(&content, strings.to_string(notes_out))
		strings.write_string(&content, "</g>")
	}
	if strings.builder_len(actors_out) > 0 {
		strings.write_string(&content, `<g class="diagram-nodes">`)
		strings.write_string(&content, strings.to_string(actors_out))
		strings.write_string(&content, "</g>")
	}
	strings.write_string(&content, "</g>")
	svg := shared.svg_document(
		"sequence",
		width,
		height,
		size,
		options,
		{acc_title = db.acc_title.? or_else "", acc_descr = db.acc_descr.? or_else ""},
		strings.to_string(content),
	)
	return {svg, width, height, nil}
}
