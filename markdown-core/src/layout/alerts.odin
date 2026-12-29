package layout

import "../base"
import "../document"
import "../svg"
import "../text"
import "core:math"
import "core:strings"

// The title of an alert: a step below the size of body text, semibold,
// in one line of the height of its size, as the web page has it
// (`.markdown-alert-title`: 0.87em, line-height 1).
ALERT_TITLE_SCALE :: 0.87

alert_title_size :: proc(l: ^Layout) -> f32 {
	return l.m.body * ALERT_TITLE_SCALE
}

alert_title_line :: proc(l: ^Layout) -> f32 {
	return math.round(alert_title_size(l))
}

// The look of the title of an alert, and of the title of its type that
// shows in the place of none (`place_marker`).
alert_title_look :: proc(l: ^Layout, limit: f32 = 0) -> Text_Look {
	return {size = alert_title_size(l), line_height = alert_title_line(l), heading = true, limit = limit}
}

// Places the title of an alert after its icon, in the color of its kind.
// The title of an alert that folds has a chevron after its last line,
// which points down while the alert is open and right while it is
// closed, as the web page has it (`summary.markdown-alert-title::after`).
// The title of a "<details>" is a "<summary>" as a browser shows it: the
// text of the page after the chevron, at the left of its first line.
// Returns the y below it.
@(private)
place_alert_title :: proc(l: ^Layout, block: int, b: ^document.Block, para: int, x, y, width: f32) -> f32 {
	kind, fold := document.alert_of(b)
	details := kind == .Details
	if !details {
		l.work.paras[para].tint = u8(kind) + 1
	}
	rtl := l.work.paras[para].rtl
	lines := len(l.work.lines)
	room := alert_title_room(l, b, width)
	title_x := x + alert_title_x(l, b)
	if rtl {
		title_x = details ? x : x + (folds(b) ? alert_chevron_room(l) : 0)
	}
	bottom := place_para(l, para, title_x, y, room, rtl ? .Right : .Left)
	if fold != .None && len(l.work.lines) > lines {
		size := alert_title_size(l)
		line := details ? l.work.lines[lines] : l.work.lines[len(l.work.lines) - 1]
		chevron_x: f32
		if rtl {
			chevron_x = details ? x + width - size : line.x - alert_chevron_room(l)
		} else {
			chevron_x = details ? x : line.x + line.line.width + alert_chevron_room(l) - size
		}
		icon := alert_closed(l, block, b) ? ICON_CLOSED : ICON_OPEN
		cy := details ? line.top + (line.height - size) / 2 : alert_title_middle(l, line.top, line.height) - size / 2
		append(&l.work.decor, Decor{x = chevron_x, y = cy, w = size, h = size, color = alert_color(l, kind), icon = icon, kind = .Icon})
	}
	return bottom
}

// True for the title of an alert in the small look of titles
// (`alert_title_look`); not the title of a "<details>", which has the
// look of the text of the page.
alert_small_title :: proc(b: ^document.Block) -> bool {
	if b == nil || b.marker != .Alert {
		return false
	}
	kind, _ := document.alert_of(b)
	return kind != .Details
}

// How far the text of the title of an alert is from the left of its
// block: after its icon, or after the chevron of a "<details>".
alert_title_x :: proc(l: ^Layout, b: ^document.Block) -> f32 {
	return alert_small_title(b) ? alert_icon_room(l) : alert_chevron_room(l)
}

// The middle of the capital letters of the title of an alert in its line
// at `top`: the middle of its icon and its chevron. Each font places its
// letters in a line in its own way, so this is not the middle of the line.
@(private)
alert_title_middle :: proc(l: ^Layout, top, height: f32) -> f32 {
	title := font(l, .Semibold, alert_title_size(l))
	ascent, descent, _ := text.font_metrics(title)
	return line_baseline(top, height, ascent, descent) - text.font_cap_height(title) / 2
}

// The room of the text of the title of an alert in the room of its
// block: after its icon, and before its chevron when it folds.
alert_title_room :: proc(l: ^Layout, b: ^document.Block, width: f32) -> f32 {
	if kind, _ := document.alert_of(b); kind == .Details {
		return max(width - alert_chevron_room(l), ROOM_LEAST)
	}
	return max(width - alert_icon_room(l) - (folds(b) ? alert_chevron_room(l) : 0), ROOM_LEAST)
}

// The room of the chevron after the title of an alert that folds: the
// space before it and the chevron, as high as the size of the title.
alert_chevron_room :: proc(l: ^Layout) -> f32 {
	return 1.35 * alert_title_size(l)
}

// The room of the icon before the title: the icon, as high as the size
// of the title, and half of that after it.
alert_icon_room :: proc(l: ^Layout) -> f32 {
	return 1.5 * alert_title_size(l)
}

// GitHub's colors of alerts on a light page: the ones of a style with
// none (`Style.alert`).
@(private)
ALERT_COLORS := [7]base.Color {
	{0x09, 0x69, 0xda, 255},
	{0x1a, 0x7f, 0x37, 255},
	{0x82, 0x50, 0xdf, 255},
	{0x9a, 0x67, 0x00, 255},
	{0xd1, 0x24, 0x2f, 255},
	{0x1b, 0x7c, 0x83, 255},
	{0xbc, 0x4c, 0x00, 255},
}

// The color of the icon and the title of an alert of a kind, as the web
// page gives the kinds their colors.
alert_color :: proc(l: ^Layout, kind: document.Alert_Kind) -> base.Color {
	index: int
	switch kind {
	case .Note, .Info, .Todo:
		index = 0
	case .Tip, .Success:
		index = 1
	case .Important, .Example:
		index = 2
	case .Warning:
		index = 3
	case .Caution, .Failure, .Danger, .Bug:
		index = 4
	case .Abstract:
		index = 5
	case .Question:
		index = 6
	case .Quote:
		return l.style.secondary
	case .Details:
		return l.style.text
	}
	c := l.style.alert[index]
	return c.a != 0 ? c : ALERT_COLORS[index]
}

// The icon of each kind: GitHub's icons of 16 by 16 points, the ones of
// the web page (`EscapingHTMLFormatter.AlertKind.iconPath`).
@(private)
ALERT_ICONS := [document.Alert_Kind]string {
	.Note = "M0 8a8 8 0 1 1 16 0A8 8 0 0 1 0 8Zm8-6.5a6.5 6.5 0 1 0 0 13 6.5 6.5 0 0 0 0-13ZM6.5 7.75A.75.75 0 0 1 7.25 7h1a.75.75 0 0 1 .75.75v2.75h.25a.75.75 0 0 1 0 1.5h-2a.75.75 0 0 1 0-1.5h.25v-2h-.25a.75.75 0 0 1-.75-.75ZM8 6a1 1 0 1 1 0-2 1 1 0 0 1 0 2Z",
	.Tip = "M8 1.5c-2.363 0-4 1.69-4 3.75 0 .984.424 1.625.984 2.304l.214.253c.223.264.47.556.673.848.284.411.537.896.621 1.49a.75.75 0 0 1-1.484.211c-.04-.282-.163-.547-.37-.847a8.456 8.456 0 0 0-.542-.68c-.084-.1-.173-.205-.268-.32C3.201 7.75 2.5 6.766 2.5 5.25 2.5 2.31 4.863 0 8 0s5.5 2.31 5.5 5.25c0 1.516-.701 2.5-1.328 3.259-.095.115-.184.22-.268.319-.207.245-.383.453-.541.681-.208.3-.33.565-.37.847a.751.751 0 0 1-1.485-.212c.084-.593.337-1.078.621-1.489.203-.292.45-.584.673-.848.075-.088.147-.173.213-.253.561-.679.985-1.32.985-2.304 0-2.06-1.637-3.75-4-3.75ZM5.75 12h4.5a.75.75 0 0 1 0 1.5h-4.5a.75.75 0 0 1 0-1.5ZM6 15.25a.75.75 0 0 1 .75-.75h2.5a.75.75 0 0 1 0 1.5h-2.5a.75.75 0 0 1-.75-.75Z",
	.Important = "M0 1.75C0 .784.784 0 1.75 0h12.5C15.216 0 16 .784 16 1.75v9.5A1.75 1.75 0 0 1 14.25 13H8.06l-2.573 2.573A1.458 1.458 0 0 1 3 14.543V13H1.75A1.75 1.75 0 0 1 0 11.25Zm1.75-.25a.25.25 0 0 0-.25.25v9.5c0 .138.112.25.25.25h2a.75.75 0 0 1 .75.75v2.19l2.72-2.72a.749.749 0 0 1 .53-.22h6.5a.25.25 0 0 0 .25-.25v-9.5a.25.25 0 0 0-.25-.25Zm7 2.25v2.5a.75.75 0 0 1-1.5 0v-2.5a.75.75 0 0 1 1.5 0ZM9 9a1 1 0 1 1-2 0 1 1 0 0 1 2 0Z",
	.Warning = "M6.457 1.047c.659-1.234 2.427-1.234 3.086 0l6.082 11.378A1.75 1.75 0 0 1 14.082 15H1.918a1.75 1.75 0 0 1-1.543-2.575Zm1.763.707a.25.25 0 0 0-.44 0L1.698 13.132a.25.25 0 0 0 .22.368h12.164a.25.25 0 0 0 .22-.368Zm.53 3.996v2.5a.75.75 0 0 1-1.5 0v-2.5a.75.75 0 0 1 1.5 0ZM9 11a1 1 0 1 1-2 0 1 1 0 0 1 2 0Z",
	.Caution = "M4.47.22A.749.749 0 0 1 5 0h6c.199 0 .389.079.53.22l4.25 4.25c.141.14.22.331.22.53v6a.749.749 0 0 1-.22.53l-4.25 4.25A.749.749 0 0 1 11 16H5a.749.749 0 0 1-.53-.22L.22 11.53A.749.749 0 0 1 0 11V5c0-.199.079-.389.22-.53Zm.84 1.28L1.5 5.31v5.38l3.81 3.81h5.38l3.81-3.81V5.31L10.69 1.5ZM8 4a.75.75 0 0 1 .75.75v3.5a.75.75 0 0 1-1.5 0v-3.5A.75.75 0 0 1 8 4Zm0 8a1 1 0 1 1 0-2 1 1 0 0 1 0 2Z",
	.Abstract = "M2.5 1.75v11.5c0 .138.112.25.25.25h3.17a.75.75 0 0 1 0 1.5H2.75A1.75 1.75 0 0 1 1 13.25V1.75C1 .784 1.784 0 2.75 0h8.5C12.216 0 13 .784 13 1.75v7.736a.75.75 0 0 1-1.5 0V1.75a.25.25 0 0 0-.25-.25h-8.5a.25.25 0 0 0-.25.25Zm13.274 9.537v-.001l-4.557 4.45a.75.75 0 0 1-1.055-.008l-1.943-1.95a.75.75 0 0 1 1.062-1.058l1.419 1.425 4.026-3.932a.75.75 0 1 1 1.048 1.074ZM4.75 4h4.5a.75.75 0 0 1 0 1.5h-4.5a.75.75 0 0 1 0-1.5ZM4 7.75A.75.75 0 0 1 4.75 7h2a.75.75 0 0 1 0 1.5h-2A.75.75 0 0 1 4 7.75Z",
	.Info = "M0 8a8 8 0 1 1 16 0A8 8 0 0 1 0 8Zm8-6.5a6.5 6.5 0 1 0 0 13 6.5 6.5 0 0 0 0-13ZM6.5 7.75A.75.75 0 0 1 7.25 7h1a.75.75 0 0 1 .75.75v2.75h.25a.75.75 0 0 1 0 1.5h-2a.75.75 0 0 1 0-1.5h.25v-2h-.25a.75.75 0 0 1-.75-.75ZM8 6a1 1 0 1 1 0-2 1 1 0 0 1 0 2Z",
	.Todo = "M0 8a8 8 0 1 1 16 0A8 8 0 0 1 0 8Zm1.5 0a6.5 6.5 0 1 0 13 0 6.5 6.5 0 0 0-13 0Zm10.28-1.72-4.5 4.5a.75.75 0 0 1-1.06 0l-2-2a.751.751 0 0 1 .018-1.042.751.751 0 0 1 1.042-.018l1.47 1.47 3.97-3.97a.751.751 0 0 1 1.042.018.751.751 0 0 1 .018 1.042Z",
	.Success = "M13.78 4.22a.75.75 0 0 1 0 1.06l-7.25 7.25a.75.75 0 0 1-1.06 0L2.22 9.28a.751.751 0 0 1 .018-1.042.751.751 0 0 1 1.042-.018L6 10.94l6.72-6.72a.75.75 0 0 1 1.06 0Z",
	.Question = "M0 8a8 8 0 1 1 16 0A8 8 0 0 1 0 8Zm8-6.5a6.5 6.5 0 1 0 0 13 6.5 6.5 0 0 0 0-13ZM6.92 6.085h.001a.749.749 0 1 1-1.342-.67c.169-.339.436-.701.849-.977C6.845 4.16 7.369 4 8 4a2.756 2.756 0 0 1 1.637.525c.503.377.863.965.863 1.725 0 .448-.115.83-.329 1.15-.205.307-.47.513-.692.662-.109.072-.22.138-.313.195l-.006.004a6.24 6.24 0 0 0-.26.16.952.952 0 0 0-.276.245.75.75 0 0 1-1.248-.832c.184-.264.42-.489.692-.661.103-.067.207-.132.313-.195l.007-.004c.1-.061.182-.11.258-.161a.969.969 0 0 0 .277-.245C8.96 6.514 9 6.427 9 6.25a.612.612 0 0 0-.262-.525A1.27 1.27 0 0 0 8 5.5c-.369 0-.595.09-.74.187a1.01 1.01 0 0 0-.34.398ZM9 11a1 1 0 1 1-2 0 1 1 0 0 1 2 0Z",
	.Failure = "M3.72 3.72a.75.75 0 0 1 1.06 0L8 6.94l3.22-3.22a.749.749 0 0 1 1.275.326.749.749 0 0 1-.215.734L9.06 8l3.22 3.22a.749.749 0 0 1-.326 1.275.749.749 0 0 1-.734-.215L8 9.06l-3.22 3.22a.751.751 0 0 1-1.042-.018.751.751 0 0 1-.018-1.042L6.94 8 3.72 4.78a.75.75 0 0 1 0-1.06Z",
	.Danger = "M9.504.43a1.516 1.516 0 0 1 2.437 1.713L10.415 5.5h2.123c1.57 0 2.346 1.909 1.22 3.004l-7.34 7.142a1.249 1.249 0 0 1-.871.354h-.302a1.25 1.25 0 0 1-1.157-1.723L5.633 10.5H3.462c-1.57 0-2.346-1.909-1.22-3.004L9.503.429Zm1.047 1.074L3.286 8.571A.25.25 0 0 0 3.462 9H6.75a.75.75 0 0 1 .694 1.034l-1.713 4.188 6.982-6.793A.25.25 0 0 0 12.538 7H9.25a.75.75 0 0 1-.683-1.06l2.008-4.418.003-.006a.036.036 0 0 0-.004-.009l-.006-.006-.008-.001c-.003 0-.006.002-.009.004Z",
	.Bug = "M4.72.22a.75.75 0 0 1 1.06 0l1 .999a3.488 3.488 0 0 1 2.441 0l.999-1a.748.748 0 0 1 1.265.332.75.75 0 0 1-.205.729l-.775.776c.616.63.995 1.493.995 2.444v.327c0 .1-.009.197-.025.292.408.14.764.392 1.029.722l1.968-.787a.75.75 0 0 1 .556 1.392L13 7.258V9h2.25a.75.75 0 0 1 0 1.5H13v.5c0 .409-.049.806-.141 1.186l2.17.868a.75.75 0 0 1-.557 1.392l-2.184-.873A4.997 4.997 0 0 1 8 16a4.997 4.997 0 0 1-4.288-2.427l-2.183.873a.75.75 0 0 1-.558-1.392l2.17-.868A5.036 5.036 0 0 1 3 11v-.5H.75a.75.75 0 0 1 0-1.5H3V7.258L.971 6.446a.75.75 0 0 1 .558-1.392l1.967.787c.265-.33.62-.583 1.03-.722a1.677 1.677 0 0 1-.026-.292V4.5c0-.951.38-1.814.995-2.444L4.72 1.28a.75.75 0 0 1 0-1.06Zm.53 6.28a.75.75 0 0 0-.75.75V11a3.5 3.5 0 1 0 7 0V7.25a.75.75 0 0 0-.75-.75ZM6.173 5h3.654A.172.172 0 0 0 10 4.827V4.5a2 2 0 1 0-4 0v.327c0 .096.077.173.173.173Z",
	.Example = "M5.75 2.5h8.5a.75.75 0 0 1 0 1.5h-8.5a.75.75 0 0 1 0-1.5Zm0 5h8.5a.75.75 0 0 1 0 1.5h-8.5a.75.75 0 0 1 0-1.5Zm0 5h8.5a.75.75 0 0 1 0 1.5h-8.5a.75.75 0 0 1 0-1.5ZM2 14a1 1 0 1 1 0-2 1 1 0 0 1 0 2Zm1-6a1 1 0 1 1-2 0 1 1 0 0 1 2 0ZM2 4a1 1 0 1 1 0-2 1 1 0 0 1 0 2Z",
	// A "<details>" has no icon of its kind, only its chevron.
	.Details = "",
	.Quote = "M1.75 2.5h10.5a.75.75 0 0 1 0 1.5H1.75a.75.75 0 0 1 0-1.5Zm4 5h8.5a.75.75 0 0 1 0 1.5h-8.5a.75.75 0 0 1 0-1.5Zm0 5h8.5a.75.75 0 0 1 0 1.5h-8.5a.75.75 0 0 1 0-1.5ZM2.5 7.75v6a.75.75 0 0 1-1.5 0v-6a.75.75 0 0 1 1.5 0Z",
}

// The chevron of an alert that folds: GitHub's chevron that points
// right, the one of the web page (`alertChevronMask`). The one that
// points down is the same shape, turned.
@(private)
ALERT_CHEVRON :: "M6.22 3.22a.75.75 0 0 1 1.06 0l4.25 4.25a.75.75 0 0 1 0 1.06l-4.25 4.25a.751.751 0 0 1-1.042-.018.751.751 0 0 1-.018-1.042L9.94 8 6.22 4.28a.75.75 0 0 1 0-1.06Z"

// An icon of an alert (`Decor_Kind.Icon`): the one of a kind
// (`document.Alert_Kind`, by its number), or a chevron.
Icon :: distinct u8

// The chevron of an alert that folds points right while the alert is
// closed and down while it is open. The icons between the two are the
// steps of its turn, for the frames after a click (`fold_turn`).
CHEVRON_TURNS :: 12
ICON_CLOSED :: Icon(len(document.Alert_Kind))
ICON_OPEN :: ICON_CLOSED + CHEVRON_TURNS
// The icons of the pills of release notes come after them
// (`RELEASE_ICONS`).
ICON_RELEASE :: ICON_OPEN + 1
ICONS :: int(ICON_RELEASE) + len(Release_Icon)

// The number of the shape of an icon in the gray atlas
// (`text.cache_shape`).
@(private)
ALERT_ICON_SHAPE :: u64(0xA1E7_0000)

// The steps of an icon, in parts of its size (0 to 1, y down). Made from
// its path the first time, and kept by the layout.
@(private)
alert_icon :: proc(l: ^Layout, icon: Icon) -> []base.Step {
	if steps := l.icons[icon]; steps != nil {
		return steps
	}
	segments := make([dynamic]svg.Segment, context.temp_allocator)
	path := ALERT_CHEVRON
	switch {
	case icon < ICON_CLOSED:
		path = ALERT_ICONS[document.Alert_Kind(icon)]
	case icon >= ICON_RELEASE:
		path = RELEASE_ICONS[Release_Icon(icon - ICON_RELEASE)]
	}
	svg.path_segments(path, &segments)
	steps := make([]base.Step, len(segments))
	// A chevron is turned to the right around its middle, a quarter turn
	// for the open one: each point (x, y) is at (1 - y, x) then.
	turn := icon > ICON_CLOSED && icon < ICON_RELEASE ? f32(icon - ICON_CLOSED) / CHEVRON_TURNS * math.PI / 2 : 0
	sin, cos := math.sin(turn), math.cos(turn)
	for s, i in segments {
		p: [6]f32
		for at in 0 ..< 3 {
			x, y := f32(s.p[at * 2]) / 16 - 0.5, f32(s.p[at * 2 + 1]) / 16 - 0.5
			p[at * 2], p[at * 2 + 1] = 0.5 + x * cos - y * sin, 0.5 + x * sin + y * cos
		}
		switch s.kind {
		case .Move:
			steps[i] = {op = .Move, x = p[0], y = p[1]}
		case .Line:
			steps[i] = {op = .Line, x = p[0], y = p[1]}
		case .Cubic:
			steps[i] = {op = .Cubic, x1 = p[0], y1 = p[1], x2 = p[2], y2 = p[3], x = p[4], y = p[5]}
		case .Close:
			steps[i] = {op = .Close}
		}
	}
	l.icons[icon] = steps
	return steps
}

// The title that a title block with no text shows (`document.alert_title`):
// for a "<details>" with no "<summary>", the word of the host, as a
// browser shows one.
alert_default_title :: proc(l: ^Layout, block: int, b: ^document.Block) -> string {
	if kind, _ := document.alert_of(b); kind == .Details {
		return (l.words != nil ? l.words : &DEFAULT_WORDS).details
	}
	if len(l.alert_titles) > 0 {
		tag := strings.to_lower(document.alert_type(l.doc, block), context.temp_allocator)
		if title, ok := l.alert_titles[tag]; ok {
			return title
		}
	}
	return document.alert_title(l.doc, block)
}

// The icon of the title of an alert at the start of its line: as high as
// the title, in the middle of its capital letters.
@(private)
place_alert_icon :: proc(l: ^Layout, b: ^document.Block, x, width, y: f32) {
	kind, _ := document.alert_of(b)
	size := alert_title_size(l)
	ix := block_rtl(b) ? x + width - size : x
	append(&l.work.decor, Decor{x = ix, y = alert_title_middle(l, y, alert_title_line(l)) - size / 2, w = size, h = size, color = alert_color(l, kind), icon = Icon(kind), kind = .Icon})
}

// The quad of the icon of an alert (`Decor_Kind.Icon`), from the gray
// atlas, made the first time at its size in pixels.
@(private)
icon_quad :: proc(l: ^Layout, cache: ^text.Glyph_Cache, d: Decor, top, origin_y: f64) -> (base.Quad, bool) {
	scale := cache.scale
	e, state := text.cache_shape(cache, ALERT_ICON_SHAPE + u64(d.icon), alert_icon(l, d.icon), d.w * scale, true)
	if state == .No_Room || e.w == 0 {
		return {}, false
	}
	return text.entry_quad(e, math.floor(d.x * scale), f32(page_pixel(top, d.y, scale) - origin_y), d.color), true
}
