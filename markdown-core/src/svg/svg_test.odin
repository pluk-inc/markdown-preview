package svg

import "core:encoding/base64"
import "core:encoding/json"
import "core:encoding/xml"
import "core:fmt"
import "core:math"
import "core:strings"
import "core:testing"

// The pixel of a drawing at a time: blue, green, red, alpha.
@(private = "file")
pixel :: proc(t: ^testing.T, source: string, time: f64, x, y: int, loc := #caller_location) -> [4]u8 {
	s, ok := open(transmute([]u8)source)
	testing.expect(t, ok, "the drawing did not open", loc = loc)
	if !ok {
		return {}
	}
	defer close(s)
	pixels := make([]u8, 100 * 100 * 4)
	defer delete(pixels)
	testing.expect(t, draw(s, time, 100, 100, raw_data(pixels), 400), "no draw", loc = loc)
	at := (y * 100 + x) * 4
	return {pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3]}
}

RED :: [4]u8{0, 0, 255, 255}
BLUE :: [4]u8{255, 0, 0, 255}
GREEN :: [4]u8{0, 255, 0, 255}
CLEAR :: [4]u8{0, 0, 0, 0}

@(test)
test_shapes_and_their_fills :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg"><rect x="10" y="10" width="30" height="30" fill="#ff0000"/><g transform="translate(50,50)" fill="#0000ff"><ellipse cx="20" cy="20" rx="15" ry="15"/><path d="M-40 10 h20 v20 h-20 z" fill="#f00"/></g></svg>`
	testing.expect_value(t, pixel(t, source, 0, 20, 20), RED)
	// The rows go down, as the y of the drawing does.
	testing.expect_value(t, pixel(t, source, 0, 20, 80), CLEAR)
	// The group moves its shapes and gives them its fill.
	testing.expect_value(t, pixel(t, source, 0, 70, 70), BLUE)
	testing.expect_value(t, pixel(t, source, 0, 20, 70), RED)
	testing.expect_value(t, pixel(t, source, 0, 95, 5), CLEAR)
}

@(test)
test_a_value_at_a_time :: proc(t: ^testing.T) {
	// A square that goes to the right in one second, again and again.
	source := `<svg viewBox="0 0 100 100"><g transform="translate(0,0)"><animateTransform attributeName="transform" type="translate" dur="1s" begin="0s" calcMode="linear" values="0 0;60 0" keyTimes="0;1" repeatCount="indefinite"/><rect x="0" y="0" width="20" height="20" fill="#ff0000"/></g></svg>`
	testing.expect_value(t, pixel(t, source, 0, 10, 10), RED)
	testing.expect_value(t, pixel(t, source, 0.5, 10, 10), CLEAR)
	testing.expect_value(t, pixel(t, source, 0.5, 40, 10), RED)
	// The time after the end is a time of the next round.
	testing.expect_value(t, pixel(t, source, 1.5, 40, 10), RED)
	// A thing that shows only in the second half.
	shown := `<svg viewBox="0 0 100 100"><g display="none"><animate attributeName="display" dur="2s" begin="0s" calcMode="discrete" values="none;inline" keyTimes="0;0.5" repeatCount="indefinite"/><rect width="100" height="100" fill="#0000ff"/></g></svg>`
	testing.expect_value(t, pixel(t, shown, 0.5, 50, 50), CLEAR)
	testing.expect_value(t, pixel(t, shown, 1.5, 50, 50), BLUE)
	// One that plays one time stays at its end.
	once := `<svg viewBox="0 0 100 100"><rect x="0" y="0" width="20" height="20" fill="#ff0000"><animate attributeName="x" dur="1s" begin="0s" calcMode="linear" values="0;80" keyTimes="0;1" fill="freeze"/></rect></svg>`
	testing.expect_value(t, pixel(t, once, 5, 90, 10), RED)
	testing.expect_value(t, pixel(t, once, 5, 10, 10), CLEAR)
}

@(test)
test_a_mask_of_cover_and_a_gradient :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100"><defs><mask id="m" maskUnits="userSpaceOnUse" maskContentUnits="userSpaceOnUse" x="0" y="0" width="100" height="100" mask-type="alpha"><rect x="0" y="0" width="50" height="100" fill="#000000"/></mask><linearGradient id="g" gradientUnits="userSpaceOnUse" spreadMethod="pad" x1="0" y1="0" x2="0" y2="100"><stop offset="0%" stop-color="#ff0000"/><stop offset="100%" stop-color="#0000ff"/></linearGradient></defs><g mask="url(#m)"><rect width="100" height="100" fill="url(#g)"/></g></svg>`
	// Only where the mask has something, in the colors of the gradient.
	top := pixel(t, source, 0, 25, 2)
	bottom := pixel(t, source, 0, 25, 97)
	testing.expect(t, top[2] > 240 && top[0] < 15 && top[3] == 255)
	testing.expect(t, bottom[0] > 240 && bottom[2] < 15 && bottom[3] == 255)
	testing.expect_value(t, pixel(t, source, 0, 75, 50), CLEAR)
}

@(test)
test_the_time_of_an_animation :: proc(t: ^testing.T) {
	still := `<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="#000000"/></svg>`
	s, ok := open(transmute([]u8)still)
	testing.expect(t, ok)
	testing.expect_value(t, s.duration, 0)
	close(s)
	loop := `<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="#000000"><animate attributeName="x" dur="4.5s" begin="0s" values="0;5" keyTimes="0;1" repeatCount="indefinite"/><animate attributeName="y" dur="1s" begin="-1s" values="0;5" keyTimes="0;1" fill="freeze"/></rect></svg>`
	s, ok = open(transmute([]u8)loop)
	testing.expect(t, ok)
	testing.expect_value(t, s.duration, 4.5)
	testing.expect(t, s.repeats)
	close(s)
}

// A drawing with a part that the code does not draw does not open: the
// host draws it in another way, and not wrong.
@(test)
test_what_the_code_does_not_draw :: proc(t: ^testing.T) {
	refused := [?]string {
		`<svg viewBox="0 0 10 10"><use href="#a"/></svg>`,
		`<svg width="100%" height="10"><rect width="5" height="5" fill="#000"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="#000"><animate attributeName="fill" dur="1s" values="#000;#fff"/></rect></svg>`,
		// A mask in a mask, which can be the same mask with no end.
		`<svg viewBox="0 0 10 10"><defs><mask id="m" maskUnits="userSpaceOnUse" mask-type="alpha"><g mask="url(#m)"><rect width="5" height="5" fill="#000"/></g></mask></defs><rect mask="url(#m)" width="5" height="5" fill="#000"/></svg>`,
		`<svg viewBox="0 0 10 10"><defs><clipPath id="c"><path clip-rule="evenodd" d="M0 0h5v5z"/><rect width="5" height="5"/></clipPath></defs><rect clip-path="url(#c)" width="9" height="9"/></svg>`,
		`<svg viewBox="0 0 10 10"><style>rect{fill:red}</style><rect width="5" height="5"/></svg>`,
		`<svg viewBox="0 0 10 10"><style>a:hover rect,rect{fill:red}</style><rect width="5" height="5"/></svg>`,
		`<svg viewBox="0 0 10 10"><filter id="f"><feGaussianBlur stdDeviation="1"/><feDropShadow dx="1" dy="1" stdDeviation="1"/></filter><rect width="5" height="5" filter="url(#f)"/></svg>`,
		`<svg viewBox="0 0 10 10"><filter id="f"><feGaussianBlur in="SourceAlpha" stdDeviation="1"/></filter><rect width="5" height="5" filter="url(#f)"/></svg>`,
		`<svg viewBox="0 0 10 10"><filter id="f" x="0" width="1"><feGaussianBlur stdDeviation="1"/></filter><rect width="5" height="5" filter="url(#f)"/></svg>`,
		`<svg viewBox="0 0 10 10"><style>rect:not(:hover){fill:red}</style><rect width="5" height="5"/></svg>`,
		`<svg viewBox="0 0 10 10"><style>/* :hover below */ rect{fill:red}</style><rect width="5" height="5"/></svg>`,
		`<svg viewBox="0 0 10 10"><style>rect[id=":hover"]{fill:red}</style><rect id=":hover" width="5" height="5"/></svg>`,
		`<svg viewBox="0 0 10 10"><filter id="f"><feGaussianBlur stdDeviation="1 2"/></filter><rect width="5" height="5" filter="url(#f)"/></svg>`,
		`<svg viewBox="0 0 10 10"><filter id="f"><feGaussianBlur stdDeviation="1"/></filter><g filter="url(#f)"><rect width="5" height="5" filter="url(#f)"/></g></svg>`,
		`<svg viewBox="0 0 10 10"><filter id="f"><feGaussianBlur stdDeviation="1"/></filter><mask id="m"><rect width="5" height="5" filter="url(#f)"/></mask><rect width="5" height="5" mask="url(#m)"/></svg>`,
		`<svg viewBox="0 0 10 10"><text textLength="9">a<tspan>b</tspan></text></svg>`,
		`<svg viewBox="0 0 10 10"><text textLength="9" lengthAdjust="spacingAndGlyphs">ab</text></svg>`,
		`<svg viewBox="0 0 10 10"><text textLength="0">ab</text></svg>`,
		// A shape of a clip path with a transform.
		`<svg viewBox="0 0 10 10"><defs><clipPath id="c"><rect width="5" height="5" transform="translate(3,0)"/></clipPath></defs><rect clip-path="url(#c)" width="9" height="9" fill="#000"/></svg>`,
		// Times with no loop that the code plays.
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="#000"><animate attributeName="x" dur="1e100s" begin="0s" values="0;5" repeatCount="indefinite"/></rect></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="#000"><animate attributeName="x" dur="2s" begin="0s" values="0;5" repeatCount="indefinite"/><animate attributeName="y" dur="0.7s" begin="0s" values="0;5" repeatCount="indefinite"/></rect></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="#000"><animate attributeName="x" dur="2s" begin="0s" values="0;5" repeatCount="indefinite"/><animate attributeName="y" dur="1s" begin="0s" values="0;5" fill="freeze"/></rect></svg>`,
		// Parts of SVG and CSS that the code does not draw.
		`<svg viewBox="0 0 10 10"><foreignObject width="5" height="5"/></svg>`,
		`<svg viewBox="0 0 10 10"><text style="letter-spacing:2px">a</text></svg>`,
		`<svg viewBox="0 0 10 10"><text text-decoration="line-through">a</text></svg>`,
		`<svg viewBox="0 0 10 10"><text x="1 2 3">abc</text></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" style="filter:blur(2px)"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="var(--none)"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="hsl(0, 0%, 0%)"/></svg>`,
		`<svg viewBox="0 0 10 10"><defs><linearGradient id="g" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#000"/></linearGradient></defs><text fill="url(#g)">a</text></svg>`,
		// A run of a text is drawn with the text: a clip, a mask, or a
		// filter of the run alone is not drawn.
		`<svg viewBox="0 0 10 10"><defs><clipPath id="c"><rect width="5" height="5"/></clipPath></defs><text>a<tspan clip-path="url(#c)">b</tspan></text></svg>`,
		`<svg viewBox="0 0 10 10"><defs><mask id="m" maskUnits="userSpaceOnUse" maskContentUnits="userSpaceOnUse" mask-type="alpha"><rect width="5" height="5"/></mask></defs><text>a<tspan mask="url(#m)">b</tspan></text></svg>`,
		`<svg viewBox="0 0 10 10"><defs><filter id="f"><feDropShadow dx="1" dy="1" stdDeviation="1"/></filter></defs><text>a<tspan filter="url(#f)">b</tspan></text></svg>`,
		// And of a link in a text.
		`<svg viewBox="0 0 10 10"><defs><clipPath id="c"><rect width="5" height="5"/></clipPath></defs><text><a clip-path="url(#c)"><tspan>H</tspan></a></text></svg>`,
		`<svg viewBox="0 0 10 10"><defs><filter id="f"><feDropShadow dx="1" dy="1" stdDeviation="1"/></filter></defs><text><a href="#x"><tspan filter="url(#f)">H</tspan></a></text></svg>`,
		// A transform of a run alone, or of a link in a text, is not
		// drawn either; nor an animation of one.
		`<svg viewBox="0 0 100 100"><text x="10" y="80"><a transform="translate(50 0)"><tspan>H</tspan></a></text></svg>`,
		`<svg viewBox="0 0 100 100"><text x="10" y="80">a<tspan transform="translate(50 0)">H</tspan></text></svg>`,
		`<svg viewBox="0 0 100 100"><text x="10" y="80">a<tspan>H<animateTransform attributeName="transform" type="translate" dur="1s" values="0 0;50 0" repeatCount="indefinite"/></tspan></text></svg>`,
		`not an svg`,
		`<html></html>`,
	}
	for source in refused {
		s, ok := open(transmute([]u8)source)
		testing.expectf(t, !ok && s == nil, "opened: %s", source)
		if ok {
			close(s)
		}
	}
	// The transform of the text itself is drawn (`draw_element`), and
	// its animation.
	drawn := [?]string {
		`<svg viewBox="0 0 100 100"><text x="10" y="80" transform="translate(50 0)"><tspan>H</tspan></text></svg>`,
		`<svg viewBox="0 0 100 100"><text x="10" y="80">H<animateTransform attributeName="transform" type="translate" dur="1s" values="0 0;50 0" repeatCount="indefinite"/></text></svg>`,
	}
	for source in drawn {
		s, ok := open(transmute([]u8)source)
		testing.expectf(t, ok, "refused: %s", source)
		if ok {
			close(s)
		}
	}
}

// The state of an animation is the same number while nothing moves.
@(test)
test_the_state_of_a_wait_is_the_same :: proc(t: ^testing.T) {
	// It moves in the first half of two seconds, and waits in the second.
	source := `<svg viewBox="0 0 100 100"><rect x="0" y="0" width="20" height="20" fill="#ff0000"><animate attributeName="x" dur="2s" begin="0s" calcMode="linear" values="0;80;80" keyTimes="0;0.5;1" repeatCount="indefinite"/></rect></svg>`
	s, ok := open(transmute([]u8)source)
	testing.expect(t, ok)
	defer close(s)
	testing.expect(t, state(s, 0.2) != state(s, 0.4))
	testing.expect_value(t, state(s, 1.2), state(s, 1.7))
	testing.expect_value(t, state(s, 0.25), state(s, 2.25))
}

@(test)
test_the_size_of_a_drawing :: proc(t: ^testing.T) {
	cases := [?]struct {
		source: string,
		size:   [2]f64,
	} {
		{`<svg width="20" height="30" viewBox="0 0 100 100"><rect width="5" height="5" fill="#000"/></svg>`, {20, 30}},
		{`<svg width="20px" height="30px" viewBox="0 0 100 100"><rect width="5" height="5" fill="#000"/></svg>`, {20, 30}},
		{`<svg width="100%" height="100%" viewBox="0 0 100 50"><rect width="5" height="5" fill="#000"/></svg>`, {100, 50}},
		{`<svg viewBox="0 0 100 50"><rect width="5" height="5" fill="#000"/></svg>`, {100, 50}},
	}
	for c in cases {
		s, ok := open(transmute([]u8)c.source)
		testing.expect(t, ok)
		if ok {
			testing.expect_value(t, s.size, c.size)
			close(s)
		}
	}
}

@(test)
test_a_turn_around_a_point :: proc(t: ^testing.T) {
	// A square at the top left, turned by a half around the middle of
	// the picture: it is at the bottom right.
	source := `<svg viewBox="0 0 100 100"><g transform="rotate(180 50 50)"><rect x="0" y="0" width="20" height="20" fill="#ff0000"/></g></svg>`
	testing.expect_value(t, pixel(t, source, 0, 90, 90), RED)
	testing.expect_value(t, pixel(t, source, 0, 10, 10), CLEAR)
}

@(test)
test_colors :: proc(t: ^testing.T) {
	cases := [?]struct {
		text: string,
		rgba: [4]f64,
	} {
		{"#ff0000", {1, 0, 0, 1}},
		{"#f00", {1, 0, 0, 1}},
		{"#f008", {1, 0, 0, 8.0 / 15}},
		{"#00ff0080", {0, 1, 0, 128.0 / 255}},
		{"rgb(255, 0, 0)", {1, 0, 0, 1}},
		{"rgba(0,0,255,0.5)", {0, 0, 1, 0.5}},
		{"rgb(100% 0% 0% / 25%)", {1, 0, 0, 0.25}},
		{"RebeccaPurple", {102.0 / 255, 51.0 / 255, 153.0 / 255, 1}},
		{"transparent", {0, 0, 0, 0}},
		// Half of each, with their alpha.
		{"color-mix(in srgb,#000 50%,#fff)", {0.5, 0.5, 0.5, 1}},
		{"color-mix(in srgb, red 25%, blue)", {0.25, 0, 0.75, 1}},
		// Parts that sum to less than 100%: the rest is transparent.
		{"color-mix(in srgb, red 20%, blue 20%)", {0.5, 0, 0.5, 0.4}},
		{"color-mix(in srgb, red 60%, blue 60%)", {0.5, 0, 0.5, 1}},
	}
	for c in cases {
		rgba, ok := color_of(c.text)
		testing.expectf(t, ok, "no color: %s", c.text)
		for i in 0 ..< 4 {
			testing.expectf(t, abs(rgba[i] - c.rgba[i]) < 1e-9, "%s: %v, not %v", c.text, rgba, c.rgba)
		}
	}
	for text in ([?]string{"#ff000", "#gg0000", "rgb(1,2)", "nocolor", "color-mix(in hsl, red, blue)"}) {
		_, ok := color_of(text)
		testing.expectf(t, !ok, "a color: %s", text)
	}
}

// A mix in a mix: one as deep as `COLOR_DEPTH` is a color, a deeper one is
// none, and so is one longer than the work of a color. A drawing with a
// deep mix is refused, and the host draws it.
@(test)
test_a_deep_color_mix :: proc(t: ^testing.T) {
	mix :: proc(depth: int) -> string {
		return strings.concatenate(
			{strings.repeat("color-mix(in srgb,", depth, context.temp_allocator), "red", strings.repeat(",blue)", depth, context.temp_allocator)},
			context.temp_allocator,
		)
	}
	_, ok := color_of(mix(COLOR_DEPTH))
	testing.expect(t, ok, "a mix as deep as the limit")
	_, ok = color_of(mix(COLOR_DEPTH + 1))
	testing.expect(t, !ok, "a mix deeper than the limit")
	_, ok = color_of(mix(100_000))
	testing.expect(t, !ok, "a mix 100,000 deep")
	_, ok = color_of(strings.concatenate({"color-mix(in srgb,red,", strings.repeat(" ", COLOR_WORK_MOST, context.temp_allocator), "blue)"}, context.temp_allocator))
	testing.expect(t, !ok, "a color longer than the work of a color")
	deep := strings.concatenate({`<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="`, mix(COLOR_DEPTH + 1), `"/></svg>`}, context.temp_allocator)
	s, opened := open(transmute([]u8)deep)
	testing.expect(t, !opened, "a drawing with a mix deeper than the limit")
	if opened {
		close(s)
	}
	free_all(context.temp_allocator)
}

@(test)
test_custom_properties :: proc(t: ^testing.T) {
	root := Vars{name = "--a", raw = "#ff0000"}
	inner := Vars{parent = &root, name = "--b", raw = "4px"}
	left := EXPANSION_MOST
	cases := [?]struct {
		text, value: string,
	} {
		{"var(--a)", "#ff0000"},
		{"var(--b, 1px)", "4px"},
		{"var(--none, #fff)", "#fff"},
		// A fallback with a var() in it, and text around them.
		{"var(--x, var(--y, var(--a)))", "#ff0000"},
		{"color-mix(in srgb,var(--a) 50%,var(--c,#000))", "color-mix(in srgb,#ff0000 50%,#000)"},
		{"fill:var(--a)", "fill:#ff0000"},
	}
	for c in cases {
		value, ok := resolve(c.text, &inner, &left)
		testing.expectf(t, ok && value == c.value, "%s: %s", c.text, value)
	}
	_, ok := resolve("var(--x)", &inner, &left)
	testing.expect(t, !ok, "a var() with no value and no fallback")
	decls: [dynamic]Declaration
	defer delete(decls)
	declarations("fill: red ; --_r:var(--diagram-radius,4px);stroke-dasharray:5 5;", &decls)
	testing.expect_value(t, len(decls), 3)
	if len(decls) == 3 {
		testing.expect_value(t, decls[1], Declaration{"--_r", "var(--diagram-radius,4px)"})
		testing.expect_value(t, decls[2], Declaration{"stroke-dasharray", "5 5"})
	}
}

// A style wins over an attribute, custom properties go down the tree,
// `currentColor` is the color that the element has.
@(test)
test_styles_in_the_drawing :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100" style="--_s:var(--diagram-surface,#ff0000);color:var(--_c,#0000ff)"><g><rect x="0" y="0" width="40" height="40" fill="#00ff00" style="fill:var(--_s)"/><rect x="50" y="0" width="40" height="40" fill="currentColor"/><rect x="0" y="50" width="40" height="40" fill="var(--_s)" fill-opacity="0"/></g></svg>`
	testing.expect_value(t, pixel(t, source, 0, 20, 20), RED)
	testing.expect_value(t, pixel(t, source, 0, 70, 20), BLUE)
	testing.expect_value(t, pixel(t, source, 0, 20, 70), CLEAR)
	// The font shorthand, and a font-family after it that wins.
	fonts := `<svg viewBox="0 0 100 100" style="font:bold 20px serif;font-family:var(--diagram-font,sans-serif)"><g font-size="14"><text>a<tspan font-size="smaller" font-weight="var(--_w, normal)" baseline-shift="sub">b</tspan></text></g></svg>`
	s, ok := open(transmute([]u8)fonts)
	testing.expect(t, ok)
	if ok {
		defer close(s)
		text := s.styles[2]
		testing.expect_value(t, text.font_size, 14)
		testing.expect_value(t, text.weight, 700)
		testing.expect_value(t, text.family, "sans-serif")
		tspan := s.styles[3]
		testing.expect(t, abs(tspan.font_size - 14 / 1.2) < 1e-9)
		testing.expect_value(t, tspan.weight, 400)
		testing.expect(t, abs(tspan.shift_height + 14 / 1.2 / 2) < 1e-9)
	}
}

// The arc of a path, as curves: where it goes, and its radius that grows.
@(test)
test_arcs :: proc(t: ^testing.T) {
	near :: proc(a, b: [2]f64) -> bool {
		return abs(a.x - b.x) < 1e-6 && abs(a.y - b.y) < 1e-6
	}
	paths := [?]string {
		"M0 0 A5 5 0 0 1 10 0",
		// A radius that is too small grows to reach.
		"M0 0 A1 1 0 0 1 10 0",
		// Flags with no space after them, and a relative arc.
		"M0 0a5 5 0 0110 0",
	}
	for d in paths {
		segments: [dynamic]Segment
		defer delete(segments)
		path_segments(d, &segments)
		testing.expectf(t, len(segments) == 3, "%s: %d parts", d, len(segments))
		if len(segments) != 3 {
			continue
		}
		// A half turn is two quarters: the first ends at the top (y goes
		// down, and this sweep turns to the top), the second at the end.
		first := segments[1].p
		testing.expectf(t, near({first[4], first[5]}, {5, -5}), "%s: %v", d, first)
		last := segments[2].p
		testing.expectf(t, near({last[4], last[5]}, {10, 0}), "%s: %v", d, last)
		// The control points of a quarter of a circle of radius 5.
		k := 5 * 4.0 / 3 * math.tan(math.PI / 8)
		testing.expectf(t, near({first[0], first[1]}, {0, -k}), "%s: %v", d, first)
	}
	// The other sweep goes the other way; a large arc of less than a half
	// takes the long way round.
	segments: [dynamic]Segment
	defer delete(segments)
	path_segments("M0 0 A5 5 0 0 0 10 0", &segments)
	testing.expect(t, len(segments) == 3 && near({segments[1].p[4], segments[1].p[5]}, {5, 5}))
	clear(&segments)
	path_segments("M0 0 A10 10 0 1 1 10 0", &segments)
	testing.expect(t, len(segments) == 5, "the long way is more than a half turn")
	clear(&segments)
	// All the commands, with their short forms.
	path_segments("M0 0 h10 v10 H0 V0 q5 -5 10 0 t10 0 c1 1 2 2 3 3 s4 4 5 5 Q1 1 2 2 T4 4 C1 1 2 2 3 3 S4 4 5 5 L1 1 l1 1 Z", &segments)
	testing.expect_value(t, len(segments), 16)
	// What follows a wrong command is not drawn.
	clear(&segments)
	path_segments("M0 0 L10 10 X 5 5 L20 20", &segments)
	testing.expect_value(t, len(segments), 2)
}

// The runs of a text, their spaces, and where each starts for its anchor.
@(test)
test_text_runs_and_anchors :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100"><text x="50" y="20" text-anchor="middle">  a
   b <tspan>c</tspan></text><text text-anchor="middle" xml:space="preserve"><tspan x="10" y="40">6H</tspan><tspan baseline-shift="sub">2</tspan><tspan> + O</tspan><tspan> </tspan><tspan x="10" y="60" text-anchor="end">x</tspan></text></svg>`
	s, ok := open(transmute([]u8)source)
	testing.expect(t, ok)
	if !ok {
		return
	}
	defer close(s)
	texts: [dynamic]xml.Element_ID
	defer delete(texts)
	for el, id in s.doc.elements[:s.doc.element_count] {
		if el.ident == "text" {
			append(&texts, xml.Element_ID(id))
		}
	}
	runs: [dynamic]Text_Run
	defer delete(runs)
	text_runs(s, texts[0], &runs)
	testing.expect_value(t, len(runs), 2)
	if len(runs) == 2 {
		// Spaces in a row are one, and none at the start and the end.
		testing.expect_value(t, runs[0].text, "a b ")
		testing.expect_value(t, runs[1].text, "c")
		runs[0].width, runs[1].width = 30, 10
		place_runs(s, runs[:])
		// One chunk of 40, in the middle of 50.
		testing.expect_value(t, runs[0].at, [2]f64{30, 20})
		testing.expect_value(t, runs[1].at, [2]f64{60, 20})
	}
	clear(&runs)
	text_runs(s, texts[1], &runs)
	testing.expect_value(t, len(runs), 5)
	if len(runs) == 5 {
		testing.expect_value(t, runs[2].text, " + O")
		testing.expect_value(t, runs[3].text, " ")
		for &run in runs {
			run.width = 10
		}
		place_runs(s, runs[:])
		// The first line is a chunk of four runs, the second its own,
		// with the anchor of its tspan.
		testing.expect_value(t, runs[0].at, [2]f64{-10, 40})
		testing.expect_value(t, runs[3].at, [2]f64{20, 40})
		testing.expect_value(t, runs[4].at, [2]f64{0, 60})
	}
	// The text is drawn: dark pixels where its letters are.
	text := `<svg viewBox="0 0 100 100"><text x="10" y="80" font-size="80" font-family="sans-serif" fill="#ff0000">H</text></svg>`
	testing.expect_value(t, pixel(t, text, 0, 18, 50), RED)
	testing.expect_value(t, pixel(t, text, 0, 90, 50), CLEAR)
}

// The copy that the XML reader gets has the spaces at the ends of a text
// as character references, and no byte that XML does not allow: a newer
// reader rejects a byte below 0x20 but a tab and a line break. A line
// end of CR LF or of a CR alone is one LF, as XML reads it.
@(test)
test_the_spaces_at_the_ends_of_a_text :: proc(t: ^testing.T) {
	source := "<svg>\n  <g>\n\t</g><text> a&amp;b\t<tspan> </tspan><tspan>\r\nc</tspan><tspan>d\r</tspan>\n</text><style> x </style></svg>\n"
	out: [dynamic]u8
	defer delete(out)
	keep_end_spaces(transmute([]u8)source, &out)
	testing.expect_value(
		t,
		string(out[:]),
		"<svg>\n  <g>\n\t</g><text>&#32;a&amp;b&#9;<tspan>&#32;</tspan><tspan>&#10;c</tspan><tspan>d&#10;</tspan>&#10;</text><style>&#32;x&#32;</style></svg>\n",
	)
	for b in out {
		testing.expect(t, b >= 0x20 || b == '\t' || b == '\n')
	}
	// The reader makes them the characters again, each one kept.
	drawing := "<svg viewBox=\"0 0 10 10\">\n  <g>\n\t</g><text xml:space=\"preserve\"> a&amp;b\t<tspan> </tspan><tspan>\r\nc</tspan>  </text></svg>\n"
	s, ok := open(transmute([]u8)drawing)
	testing.expect(t, ok)
	if !ok {
		return
	}
	defer close(s)
	text := xml.Element_ID(2)
	testing.expect_value(t, s.doc.elements[text].ident, "text")
	runs: [dynamic]Text_Run
	defer delete(runs)
	text_runs(s, text, &runs)
	testing.expect_value(t, len(runs), 4)
	if len(runs) == 4 {
		testing.expect_value(t, runs[0].text, " a&b ")
		testing.expect_value(t, runs[1].text, " ")
		testing.expect_value(t, runs[2].text, " c")
		testing.expect_value(t, runs[3].text, "  ")
	}
}

// A dashed stroke, a polygon, a rectangle with round corners of a style.
@(test)
test_strokes_and_shapes :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100"><path d="M0 10 H100" stroke="#ff0000" stroke-width="10" style="stroke-dasharray:20 20"/><polygon points="0,50 40,50 40,90 0,90" fill="#0000ff"/><rect x="50" y="50" width="40" height="40" fill="#ff0000" style="rx:var(--r, 20px)"/></svg>`
	testing.expect_value(t, pixel(t, source, 0, 10, 10), RED)
	testing.expect_value(t, pixel(t, source, 0, 30, 10), CLEAR)
	testing.expect_value(t, pixel(t, source, 0, 50, 10), RED)
	testing.expect_value(t, pixel(t, source, 0, 20, 70), BLUE)
	testing.expect_value(t, pixel(t, source, 0, 70, 70), RED)
	// The corner is round.
	testing.expect_value(t, pixel(t, source, 0, 51, 51), CLEAR)
}

// Each drawing that the diagram library writes opens with nothing that
// the code does not draw: the expected output of each type, with the
// default options and with others. The drawings that it refuses (the
// figure is then a code block) are counted for each file, so that a
// change either way shows. All of them are math as HTML
// (`<foreignObject>`, and the `<svg>` of a formula that overflows), which
// the tests' math resolver gives and the app does not.
@(test)
test_the_drawings_of_diagrams_open :: proc(t: ^testing.T) {
	refused_of :: proc(name: string) -> int {
		switch name {
		case "block-options.json":       return 1
		case "class-options.json":       return 1
		case "er-options.json":          return 1
		case "flowchart-options.json":   return 2
		case "kanban-options.json":      return 1
		case "mindmap-options.json":     return 1
		case "requirement-options.json": return 1
		case "sequence-options.json":    return 2
		case "state-options.json":       return 1
		case "swimlane-options.json":    return 1
		case "usecase-options.json":     return 1
		}
		return 0
	}
	files := #load_directory("../../pkg/diagram/oracle/expected")
	testing.expect(t, len(files) >= 66, "the expected output of each type, and with options")
	for file in files {
		value, err := json.parse(file.data)
		testing.expectf(t, err == nil, "%s does not parse", file.name)
		defer json.destroy_value(value)
		cases := value.(json.Object)["cases"].(json.Array)
		opened, refused := 0, 0
		for c in cases {
			text, has := c.(json.Object)["svg"].(json.String)
			if !has {
				continue
			}
			s, ok := open(transmute([]u8)text, empty_images = true)
			if ok {
				opened += 1
				close(s)
			} else {
				refused += 1
			}
		}
		testing.expectf(t, refused == refused_of(file.name), "%s: %d of %d drawings refused, not %d", file.name, refused, opened + refused, refused_of(file.name))
		testing.expectf(t, opened + refused > 0, "%s: no drawing", file.name)
	}
}

// A path with an error ("NaN", which JavaScript writes for a number it
// has not) opens, and draws up to the error, as a browser does.
@(test)
test_a_path_with_an_error :: proc(t: ^testing.T) {
	s, ok := open(transmute([]u8)string(`<svg viewBox="0 0 10 10"><path d="M0,0L10,0L10,10ZMNaN,NaN"/></svg>`))
	testing.expect(t, ok)
	if ok {
		close(s)
	}
	segments: [dynamic]Segment
	defer delete(segments)
	path_segments("M0,0L10,0L10,10ZMNaN,NaNL5,5", &segments)
	testing.expect_value(t, len(segments), 4)
}

// A custom property gets the value of one that its element declares
// after it, as in CSS.
@(test)
test_a_custom_property_of_a_later_declaration :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100" style="--a:var(--b,#ff0000);--b:#0000ff"><rect width="100" height="100" fill="var(--a)"/></svg>`
	testing.expect_value(t, pixel(t, source, 0, 50, 50), BLUE)
	// One in a child takes the later one of its own element too.
	child := `<svg viewBox="0 0 100 100" style="--b:#ff0000"><rect width="100" height="100" style="fill:var(--a);--a:var(--b);--b:#0000ff"/></svg>`
	testing.expect_value(t, pixel(t, child, 0, 50, 50), BLUE)
}

// Custom properties in a loop are all invalid, as in CSS, also when one
// of them has a fallback: a var() of one takes its own fallback.
@(test)
test_custom_properties_in_a_loop :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100" style="--a:var(--b);--b:var(--a,#ff0000)"><rect width="100" height="100" fill="var(--a,#0000ff)"/></svg>`
	testing.expect_value(t, pixel(t, source, 0, 50, 50), BLUE)
	// The other one of the loop, read first.
	other := `<svg viewBox="0 0 100 100" style="--a:var(--b);--b:var(--a,#ff0000)"><rect width="100" height="100" fill="var(--b,#0000ff)"/></svg>`
	testing.expect_value(t, pixel(t, other, 0, 50, 50), BLUE)
	// A property that reads one of the loop is not in it: its fallback.
	outside := `<svg viewBox="0 0 100 100" style="--a:var(--b);--b:var(--a,#ff0000);--c:var(--a,#00ff00)"><rect width="100" height="100" fill="var(--c,#0000ff)"/></svg>`
	testing.expect_value(t, pixel(t, outside, 0, 50, 50), GREEN)
	// A loop of one, with a fallback.
	own := `<svg viewBox="0 0 100 100" style="--a:var(--a,#ff0000)"><rect width="100" height="100" fill="var(--a,#0000ff)"/></svg>`
	testing.expect_value(t, pixel(t, own, 0, 50, 50), BLUE)
}

// Custom properties that double their size at each step: the drawing
// is refused when a value needs them, and costs nothing when none does.
@(test)
test_custom_properties_that_grow :: proc(t: ^testing.T) {
	// Not in the temporary allocator: `open` frees all of it.
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, `<svg viewBox="0 0 100 100" style="--p0:0123456789abcdef`)
	for i in 1 ..= 22 {
		fmt.sbprintf(&b, ";--p%d:var(--p%d)var(--p%d)", i, i - 1, i - 1)
	}
	strings.write_string(&b, `">`)
	unused := strings.concatenate({strings.to_string(b), `<rect width="100" height="100" fill="#ff0000"/></svg>`})
	defer delete(unused)
	used := strings.concatenate({strings.to_string(b), `<text font-family="var(--p22)">a</text></svg>`})
	defer delete(used)
	s, ok := open(transmute([]u8)unused)
	testing.expect(t, ok, "a drawing whose large custom properties no value needs")
	if ok {
		testing.expect(t, s.expansion > EXPANSION_MOST - 1024, "custom properties that no value needs were expanded")
		close(s)
	}
	s, ok = open(transmute([]u8)used)
	testing.expect(t, !ok, "a value of 64 MB opened")
	if ok {
		close(s)
	}
}

// `currentColor` goes down the tree as a word, and each element gives it
// its own color.
@(test)
test_current_color_of_a_child :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100" style="color:#00ff00"><g fill="currentColor" stroke="currentColor" stroke-width="0" color="#ff0000"><rect width="50" height="100" color="#0000ff"/><rect x="50" width="50" height="100"/></g></svg>`
	testing.expect_value(t, pixel(t, source, 0, 25, 50), BLUE)
	testing.expect_value(t, pixel(t, source, 0, 75, 50), RED)
}

// The opacity of a tspan, and of a group around a text.
@(test)
test_the_opacity_of_text :: proc(t: ^testing.T) {
	hidden := `<svg viewBox="0 0 100 100"><text x="10" y="80" font-size="80" font-family="sans-serif" fill="#ff0000"><tspan opacity="0">H</tspan></text></svg>`
	testing.expect_value(t, pixel(t, hidden, 0, 18, 50), CLEAR)
	styled := `<svg viewBox="0 0 100 100"><text x="10" y="80" font-size="80" font-family="sans-serif" fill="#ff0000"><tspan><tspan style="opacity:0">H</tspan></tspan></text></svg>`
	testing.expect_value(t, pixel(t, styled, 0, 18, 50), CLEAR)
	group := `<svg viewBox="0 0 100 100"><g opacity="0"><text x="10" y="80" font-size="80" font-family="sans-serif" fill="#ff0000">H</text></g></svg>`
	testing.expect_value(t, pixel(t, group, 0, 18, 50), CLEAR)
	half := `<svg viewBox="0 0 100 100"><text x="10" y="80" font-size="80" font-family="sans-serif" fill="#ff0000"><tspan opacity="0.5">H</tspan></text></svg>`
	p := pixel(t, half, 0, 18, 50)
	testing.expectf(t, p[3] > 100 && p[3] < 156, "half of the cover: %v", p)
	shown := `<svg viewBox="0 0 100 100"><text x="10" y="80" font-size="80" font-family="sans-serif" fill="#ff0000"><tspan opacity="1">H</tspan></text></svg>`
	testing.expect_value(t, pixel(t, shown, 0, 18, 50), RED)
}

@(test)
test_text_of_any_size_keeps_the_rest_of_the_drawing :: proc(t: ^testing.T) {
	for text in ([]string{
		`<text font-size="0.001">a 😀</text>`,
		`<text font-size="13" transform="scale(1 0.001)">a 😀</text>`,
		`<text font-size="13" transform="scale(3 0.15) rotate(-90)">a 😀</text>`,
		`<text font-size="13" transform="scale(30000)">a 😀</text>`,
	}) {
		source := strings.concatenate({`<svg viewBox="0 0 100 100"><g opacity="0.5">`, text, `</g><rect x="50" y="50" width="50" height="50" fill="#ff0000"/></svg>`}, context.temp_allocator)
		testing.expect_value(t, pixel(t, source, 0, 75, 75), RED)
	}
}

@(test)
test_a_shadow_is_soft_and_beside_its_shape :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100"><defs><filter id="f"><feDropShadow dx="20" dy="0" stdDeviation="4" flood-color="#0000ff" flood-opacity="1"/></filter></defs><rect x="20" y="20" width="40" height="60" fill="#ff0000" filter="url(#f)"/></svg>`
	testing.expect_value(t, pixel(t, source, 0, 40, 50), RED)
	near, edge, far := pixel(t, source, 0, 64, 50), pixel(t, source, 0, 80, 50), pixel(t, source, 0, 97, 50)
	testing.expect(t, near[0] > 240 && near[2] == 0)
	testing.expect(t, edge[3] > 90 && edge[3] < 165)
	testing.expect(t, far[3] < 10)
	testing.expect(t, pixel(t, source, 0, 5, 50)[3] < 10)
}

// A picture in the drawing is not drawn here, so the drawing is refused:
// the host draws it, with the picture. A figure is not refused.
@(test)
test_a_drawing_with_an_image_is_refused :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 10 10"><image href="data:image/png;base64,AAAA" x="0" y="0" width="10" height="10"/></svg>`
	s, opened := open(transmute([]u8)source)
	testing.expect(t, !opened, "a drawing with an image")
	if opened {
		close(s)
	}
	// A figure keeps the place of the picture empty.
	s, opened = open(transmute([]u8)source, empty_images = true)
	testing.expect(t, opened, "a figure with an image")
	if opened {
		close(s)
	}
}

// A `display` of the style wins over the attribute, and an animation of
// it over both.
@(test)
test_display_of_the_style_wins_over_the_attribute :: proc(t: ^testing.T) {
	shown := `<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="#ff0000" display="none" style="display:inline"/></svg>`
	testing.expect_value(t, pixel(t, shown, 0, 5, 5), RED)
	hidden := `<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="#ff0000" display="inline" style="display:none"/></svg>`
	testing.expect_value(t, pixel(t, hidden, 0, 5, 5), CLEAR)
	animated := `<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="#ff0000" style="display:none"><animate attributeName="display" dur="1s" begin="0s" calcMode="discrete" values="inline;inline" keyTimes="0;1" repeatCount="indefinite"/></rect></svg>`
	testing.expect_value(t, pixel(t, animated, 0.5, 5, 5), RED)
	text := `<svg viewBox="0 0 100 20"><text x="0" y="15" font-size="16" fill="#ff0000" display="none" style="display:inline">HHHHHH</text></svg>`
	s, ok := open(transmute([]u8)text)
	testing.expect(t, ok)
	if ok {
		runs: [dynamic]Text_Run
		defer delete(runs)
		text_runs(s, xml.Element_ID(1), &runs)
		testing.expect(t, len(runs) > 0, "the text of a style that shows it")
		close(s)
	}
}

// A text placed in units other than px, or at a place for each character,
// is refused, so the host draws it; one number, or one in px, opens.
@(test)
test_a_text_place_with_a_unit_is_refused :: proc(t: ^testing.T) {
	refused := [?]string{`x="50mm"`, `y="1em"`, `dx="10%"`, `x="1 2 3"`}
	for place in refused {
		source := fmt.tprintf(`<svg viewBox="0 0 100 100"><text %s>Hello</text></svg>`, place)
		s, opened := open(transmute([]u8)source)
		testing.expectf(t, !opened, "a text with %s", place)
		if opened {
			close(s)
		}
	}
	for place in ([?]string{`x="50"`, `y="20px"`, `dx="-1.5"`}) {
		source := fmt.tprintf(`<svg viewBox="0 0 100 100"><text %s>Hello</text></svg>`, place)
		s, opened := open(transmute([]u8)source)
		testing.expectf(t, opened, "a text with %s", place)
		if opened {
			close(s)
		}
	}
}

// `min()` and `max()` of lengths, also with a var() in them and one in
// another, as the corners of a treemap say them.
@(test)
test_min_and_max_of_lengths :: proc(t: ^testing.T) {
	cases := [?]struct {
		text:  string,
		value: f64,
	}{{"min(4px,0.5px)", 0.5}, {"max(4px, 0.5px)", 4}, {"min(2em,30px)", 20}, {"max(1px,min(3px,2px),0.5px)", 2}, {"min(7)", 7}}
	for c in cases {
		value, ok := length_of(c.text, 10)
		testing.expectf(t, ok && value == c.value, "%s: %v %v", c.text, value, ok)
	}
	for text in ([?]string{"min()", "min(4px,)", "min(4px,red)", "min(4px", "min(1px))"}) {
		_, ok := length_of(text, 10)
		testing.expectf(t, !ok, "a length: %s", text)
	}
	deep := strings.concatenate({strings.repeat("min(", LENGTH_DEPTH + 1, context.temp_allocator), "1px", strings.repeat(")", LENGTH_DEPTH + 1, context.temp_allocator)}, context.temp_allocator)
	_, ok := length_of(deep, 10)
	testing.expect(t, !ok, "a min() deeper than the limit")
	// A rectangle of a style with round corners of `min(var(), …)`.
	source := `<svg viewBox="0 0 100 100" style="--r:40px"><rect width="100" height="100" fill="#ff0000" style="rx:min(var(--r),50px)"/></svg>`
	testing.expect_value(t, pixel(t, source, 0, 2, 2), CLEAR)
	testing.expect_value(t, pixel(t, source, 0, 50, 50), RED)
}

// A paint of a gradient with a fallback after it, as a sankey with an
// `idPrefix` writes it: the gradient when the file has it, else the
// fallback. A stop's color can have a var(), read in the custom
// properties of the elements that the stop is in.
@(test)
test_a_paint_with_a_fallback_and_a_stop_with_a_var :: proc(t: ^testing.T) {
	missing := `<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="url(#none) #0000ff"/></svg>`
	testing.expect_value(t, pixel(t, missing, 0, 5, 5), BLUE)
	missing_var := `<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="url(#none) var(--c,#ff0000)"/></svg>`
	testing.expect_value(t, pixel(t, missing_var, 0, 5, 5), RED)
	found := `<svg viewBox="0 0 10 10" style="--b:#0000ff"><defs><linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" x2="10"><stop offset="0" stop-color="var(--b,#ff0000)"/><stop offset="1" stop-color="var(--none,#0000ff)"/></linearGradient></defs><rect width="10" height="10" fill="url(#g) #ff0000"/></svg>`
	testing.expect_value(t, pixel(t, found, 0, 5, 5), BLUE)
	// The address of the gradient can have quotes.
	for address in ([?]string{`url('#g')`, `url( '#g' )`}) {
		quoted := strings.concatenate({`<svg viewBox="0 0 10 10"><defs><linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" x2="10"><stop offset="0" stop-color="#0000ff"/><stop offset="1" stop-color="#0000ff"/></linearGradient></defs><rect width="10" height="10" fill="`, address, ` #ff0000"/></svg>`}, context.temp_allocator)
		testing.expect_value(t, pixel(t, quoted, 0, 5, 5), BLUE)
	}
	for source in ([?]string{
		`<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="url(#a) url(#b)"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="url(#a) nocolor"/></svg>`,
		`<svg viewBox="0 0 10 10"><defs><linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" x2="10"><stop offset="0" stop-color="var(--none)"/></linearGradient></defs><rect width="10" height="10" fill="url(#g)"/></svg>`,
	}) {
		s, ok := open(transmute([]u8)source)
		testing.expectf(t, !ok, "opened: %s", source)
		if ok {
			close(s)
		}
	}
}

// A declaration of a style that is no valid CSS is left out, as a
// browser does: an earlier declaration or the attribute says the
// property then. One that is valid but not drawn here still refuses the
// drawing.
@(test)
test_an_invalid_declaration_is_left_out :: proc(t: ^testing.T) {
	attribute := `<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="#0000ff" style="fill:dashed red"/></svg>`
	testing.expect_value(t, pixel(t, attribute, 0, 5, 5), BLUE)
	earlier := `<svg viewBox="0 0 10 10"><rect width="10" height="10" style="fill:#0000ff;fill:lightbl$$x$$ue;stroke-width:2 px"/></svg>`
	testing.expect_value(t, pixel(t, earlier, 0, 5, 5), BLUE)
	cases := [?]struct {
		name, value: string,
		valid:       bool,
	} {
		{"fill", "dashed red", false},
		{"fill", "lightbl$$x$$ue", false},
		{"fill", "url(#a) red", true},
		{"fill", "url(#a) nocolor", false},
		{"fill", "hsl(0 100% 50%)", true},
		{"fill", "hsl(0 100% 50%) x", false},
		{"color", "currentColor", true},
		{"stroke-width", "2 px", false},
		{"stroke-width", "2px", true},
		{"stroke-width", "min(1px, 2px)", true},
		{"stroke-dasharray", "4 2", true},
		{"stroke-dasharray", "4 red", false},
		{"opacity", "50%", true},
		{"opacity", "half", false},
		{"stroke-linecap", "wavy", false},
		{"stroke-linejoin", "arcs", true},
		{"letter-spacing", "2px", true},
		// Valid CSS that the code does not draw stays, and refuses.
		{"stroke-width", "2%", true},
		{"stroke-width", "1cm", true},
		{"stroke-width", "2PX", true},
		{"stroke-width", "1.5e1px", true},
		{"stroke-width", "2furlongs", false},
		{"stroke-width", "5.", false},
		{"stroke-width", "px", false},
		{"stroke-dasharray", "1cm 2cm", true},
		{"stroke-dasharray", "10%, 5%", true},
		{"stroke-dashoffset", "1in", true},
		{"opacity", "inf", false},
		{"fill", "Canvas", true},
		{"fill", "NONE", true},
		{"fill", "CurrentColor", true},
		{"fill", "url(#a) Canvas", true},
		{"color", "CanvasText", true},
		{"stroke-linecap", "ROUND", true},
		{"fill", "INHERIT", true},
	}
	for c in cases {
		testing.expectf(t, valid_declaration(c.name, c.value) == c.valid, "%s: %s", c.name, c.value)
	}
	for source in ([?]string{
		`<svg viewBox="0 0 10 10"><rect width="10" height="10" style="fill:hsl(0 100% 50%)"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="10" height="10" style="stroke-linejoin:arcs"/></svg>`,
		`<svg viewBox="0 0 10 10"><text style="letter-spacing:2px">a</text></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="10" height="10" stroke="#ff0000" stroke-width="1" style="stroke-width:2%"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="10" height="10" stroke="#ff0000" style="stroke-width:1cm"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="10" height="10" stroke="#ff0000" stroke-dasharray="4 2" style="stroke-dasharray:1cm 2cm"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="#ff0000" style="fill:Canvas"/></svg>`,
	}) {
		s, ok := open(transmute([]u8)source)
		testing.expectf(t, !ok, "opened: %s", source)
		if ok {
			close(s)
		}
	}
	// A keyword of a paint in other letters is the same keyword.
	no_paint := `<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="#ff0000" style="fill:NONE"/></svg>`
	testing.expect_value(t, pixel(t, no_paint, 0, 5, 5), CLEAR)
	current := `<svg viewBox="0 0 10 10" color="#0000ff"><rect width="10" height="10" fill="#ff0000" style="fill:CurrentColor"/></svg>`
	testing.expect_value(t, pixel(t, current, 0, 5, 5), BLUE)
	free_all(context.temp_allocator)
}

@(test)
test_very_large_text_is_the_small_one_with_a_larger_box :: proc(t: ^testing.T) {
	SIDE :: 60
	drawn :: proc(t: ^testing.T, source: string) -> (pixels: [SIDE * SIDE * 4]u8) {
		s, ok := open(transmute([]u8)source)
		testing.expect(t, ok)
		if ok {
			defer close(s)
			testing.expect(t, draw(s, 0, SIDE, SIDE, &pixels[0], SIDE * 4))
		}
		return
	}
	small := drawn(t, `<svg viewBox="0 0 60 60"><text x="5" y="45" font-size="40" stroke="#ff0000" stroke-width="1" text-decoration="underline">Ag</text></svg>`)
	large := drawn(t, `<svg viewBox="0 0 60000 60000"><text x="5000" y="45000" font-size="40000" stroke="#ff0000" stroke-width="1000" text-decoration="underline">Ag</text></svg>`)
	inked, differ := 0, 0
	for value, i in small {
		inked += int(value > 0)
		differ += int(abs(int(value) - int(large[i])) > 40)
	}
	testing.expectf(t, inked > 500 && differ < inked / 20, "%d of %d differ", differ, inked)
	free_all(context.temp_allocator)
}

@(test)
test_a_gradient_stop_is_not_before_the_one_that_it_follows :: proc(t: ^testing.T) {
	early := `<svg viewBox="0 0 10 10"><defs><linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" x2="10"><stop offset="0" stop-color="#ff0000"/><stop offset="0.8" stop-color="#00ff00"/><stop offset="0.2" stop-color="#0000ff"/></linearGradient></defs><rect width="10" height="10" fill="url(#g)"/></svg>`
	level := `<svg viewBox="0 0 10 10"><defs><linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" x2="10"><stop offset="0" stop-color="#ff0000"/><stop offset="0.8" stop-color="#00ff00"/><stop offset="0.8" stop-color="#0000ff"/></linearGradient></defs><rect width="10" height="10" fill="url(#g)"/></svg>`
	when ODIN_OS != .Darwin {
		testing.expect_value(t, pixel(t, early, 0, 50, 50), pixel(t, level, 0, 50, 50))
	}
}

@(test)
test_an_emoji_in_skewed_text_shows :: proc(t: ^testing.T) {
	SIDE :: 40
	pixels: [SIDE * SIDE * 4]u8
	source := `<svg viewBox="0 0 40 40"><g transform="skewX(20)"><text x="0" y="30" font-size="24">😀</text></g></svg>`
	s, ok := open(transmute([]u8)source)
	testing.expect(t, ok)
	if !ok {
		return
	}
	defer close(s)
	testing.expect(t, draw(s, 0, SIDE, SIDE, &pixels[0], SIDE * 4))
	inked := 0
	for value in pixels {
		inked += int(value > 0)
	}
	testing.expectf(t, inked > 100, "%d", inked)
}

@(test)
test_a_line_separator_does_not_end_the_text :: proc(t: ^testing.T) {
	when ODIN_OS != .Darwin {
		drawn :: proc(t: ^testing.T, separator: string) -> (pixels: [100 * 40 * 4]u8) {
			source := fmt.tprintf(`<svg viewBox="0 0 100 40"><text x="50" y="30" font-size="24" text-anchor="middle">A%sB</text></svg>`, separator)
			s, ok := open(transmute([]u8)source)
			testing.expect(t, ok)
			if ok {
				defer close(s)
				testing.expect(t, draw(s, 0, 100, 40, &pixels[0], 400))
			}
			return
		}
		spaced := drawn(t, " ")
		for separator in ([?]string{"&#x2028;", "\u2028", "\u2029", "\u0085"}) {
			testing.expectf(t, drawn(t, separator) == spaced, "%q", separator)
		}
		free_all(context.temp_allocator)
	}
}

@(test)
test_a_drawing_with_no_view_box_has_its_size :: proc(t: ^testing.T) {
	source := `<svg width="50" height="50"><rect width="25" height="50" fill="#f00"/></svg>`
	testing.expect_value(t, pixel(t, source, 0, 40, 90), RED)
	testing.expect_value(t, pixel(t, source, 0, 60, 90), CLEAR)
	whole := `<svg width="100" height="100"><rect width="100%" height="50%" fill="#f00"/><circle cx="50%" cy="75%" r="10%" fill="#f00"/></svg>`
	testing.expect_value(t, pixel(t, whole, 0, 90, 40), RED)
	testing.expect_value(t, pixel(t, whole, 0, 90, 60), CLEAR)
	testing.expect_value(t, pixel(t, whole, 0, 50, 82), RED)
	testing.expect_value(t, pixel(t, whole, 0, 50, 90), CLEAR)
	metric, metric_opened := open(transmute([]u8)string(`<svg viewBox="0 0 9 9"><rect width="9mm" height="9"/></svg>`))
	testing.expect(t, !metric_opened, "a shape in millimeters")
	close(metric)
	masked := `<svg width="100" height="100" mask="url(#m)"><mask id="m"><rect width="50%" height="100%" fill="#fff"/></mask><rect width="100" height="100" fill="#f00"/></svg>`
	testing.expect_value(t, pixel(t, masked, 0, 40, 50), RED)
	testing.expect_value(t, pixel(t, masked, 0, 60, 50), CLEAR)
	for ends in ([3]string{`x2="100%"`, `x2="100"`, ``}) {
		source := strings.concatenate({`<svg width="100" height="100"><linearGradient id="g" gradientUnits="userSpaceOnUse" `, ends, `><stop offset="50%" stop-color="#f00"/><stop offset="50%" stop-color="#00f"/></linearGradient><rect width="100" height="100" fill="url(#g)"/></svg>`}, context.temp_allocator)
		testing.expect_value(t, pixel(t, source, 0, 40, 50), RED)
	}
	round := `<svg width="100" height="100"><radialGradient id="g" gradientUnits="userSpaceOnUse"><stop offset="50%" stop-color="#f00"/><stop offset="50%" stop-color="#00f"/></radialGradient><rect width="100" height="100" fill="url(#g)"/></svg>`
	testing.expect_value(t, pixel(t, round, 0, 60, 50), RED)
	corner := `<svg width="100" height="100"><g style="--r:50px"><rect width="100" height="100" rx="var(--r)" fill="#f00"/></g></svg>`
	testing.expect_value(t, pixel(t, corner, 0, 50, 50), RED)
	testing.expect_value(t, pixel(t, corner, 0, 3, 3), CLEAR)
	ellipse := `<svg width="100" height="100"><g style="--r:40px"><ellipse cx="50" cy="50" rx="var(--r)" ry="10" fill="#f00"/></g></svg>`
	testing.expect_value(t, pixel(t, ellipse, 0, 85, 50), RED)
	testing.expect_value(t, pixel(t, ellipse, 0, 50, 65), CLEAR)
	for shape in ([2]string{`<ellipse cx="50" cy="50" ry="50"`, `<rect width="100" height="100"`}) {
		source := strings.concatenate({`<svg width="100" height="100">`, shape, ` style="rx:1px" fill="#f00"><animate attributeName="rx" dur="1s" begin="0s" values="1;49" keyTimes="0;1" fill="freeze"/></`, shape[1] == 'e' ? "ellipse" : "rect", `></svg>`}, context.temp_allocator)
		testing.expect_value(t, pixel(t, source, 2, 90, 50), RED)
		testing.expect_value(t, pixel(t, source, 2, 4, 4), CLEAR)
	}
}

@(test)
test_a_gradient_in_parts_of_its_shape :: proc(t: ^testing.T) {
	down := `<svg viewBox="0 0 100 100"><linearGradient id="g" x2="0" y2="100%"><stop offset=".5" stop-color="#f00"/><stop offset=".5" stop-color="#00f"/></linearGradient><path d="M20 40h60v40h-60z" fill="url(#g)"/></svg>`
	testing.expect_value(t, pixel(t, down, 0, 50, 45), RED)
	testing.expect_value(t, pixel(t, down, 0, 50, 75), BLUE)
	testing.expect_value(t, pixel(t, down, 0, 50, 30), CLEAR)
	round := `<svg viewBox="0 0 100 100"><radialGradient id="g"><stop offset=".5" stop-color="#f00"/><stop offset=".5" stop-color="#00f"/></radialGradient><rect x="20" y="40" width="60" height="20" fill="url(#g)"/></svg>`
	testing.expect_value(t, pixel(t, round, 0, 50, 50), RED)
	testing.expect_value(t, pixel(t, round, 0, 25, 50), BLUE)
	moved := `<svg viewBox="0 0 100 100"><linearGradient id="g" gradientUnits="userSpaceOnUse" x2="1" gradientTransform="matrix(100 0 0 1 0 0)"><stop offset=".5" stop-color="#f00"/><stop offset=".5"/></linearGradient><rect width="100" height="100" fill="url(#g)"/></svg>`
	testing.expect_value(t, pixel(t, moved, 0, 40, 50), RED)
	testing.expect_value(t, pixel(t, moved, 0, 60, 50), [4]u8{0, 0, 0, 255})
	flat := `<svg viewBox="0 0 100 100"><linearGradient id="g"><stop stop-color="#f00"/></linearGradient><path d="M0 50h100" stroke="url(#g)" stroke-width="20"/></svg>`
	testing.expect_value(t, pixel(t, flat, 0, 50, 50), CLEAR)
}

@(test)
test_the_bounds_of_a_curve :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100"><path d="M0 0C0 40 60 40 60 0"/><circle cx="50" cy="40" r="10"/><path d="M0 0L0 100ZC100 -100 0 -100 0 0"/></svg>`
	s, ok := open(transmute([]u8)source)
	testing.expect(t, ok)
	defer close(s)
	low, high := bounds_of(s, 1)
	testing.expect_value(t, low, [2]f64{0, 0})
	testing.expect_value(t, high, [2]f64{60, 30})
	low, high = bounds_of(s, 2)
	testing.expect_value(t, low, [2]f64{40, 30})
	testing.expect_value(t, high, [2]f64{60, 50})
	low, _ = bounds_of(s, 3)
	testing.expect_value(t, low.y, -75)
}

@(test)
test_a_mask_of_light :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100"><mask id="m"><rect width="40" height="100" fill="#fff"/><rect x="40" width="30" height="100"/></mask><rect width="100" height="100" fill="#f00" mask="url(#m)"/></svg>`
	testing.expect_value(t, pixel(t, source, 0, 20, 80), RED)
	testing.expect_value(t, pixel(t, source, 0, 55, 80), CLEAR)
	testing.expect_value(t, pixel(t, source, 0, 90, 80), CLEAR)
	styled := `<svg viewBox="0 0 100 100"><mask id="m" mask-type="alpha" style="mask-type:luminance"><rect width="100" height="100"/></mask><rect width="100" height="100" fill="#f00" mask="url(#m)"/></svg>`
	testing.expect_value(t, pixel(t, styled, 0, 50, 50), CLEAR)
	bounded := `<svg viewBox="0 0 100 100"><mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="50" height="100"><rect width="100" height="100" fill="#fff"/></mask><rect width="100" height="100" fill="#f00" mask="url(#m)"/></svg>`
	testing.expect_value(t, pixel(t, bounded, 0, 25, 50), RED)
	testing.expect_value(t, pixel(t, bounded, 0, 75, 50), CLEAR)
}

@(test)
test_the_even_odd_rule :: proc(t: ^testing.T) {
	filled := `<svg viewBox="0 0 100 100"><path fill="#f00" fill-rule="evenodd" d="M0 0h100v100h-100zM30 30h40v40h-40z"/></svg>`
	testing.expect_value(t, pixel(t, filled, 0, 10, 50), RED)
	testing.expect_value(t, pixel(t, filled, 0, 50, 50), CLEAR)
	clipped := `<svg viewBox="0 0 100 100"><clipPath id="c"><path clip-rule="evenodd" d="M0 0h100v100h-100zM30 30h40v40h-40z"/></clipPath><rect width="100" height="100" fill="#f00" clip-path="url(#c)"/></svg>`
	testing.expect_value(t, pixel(t, clipped, 0, 10, 50), RED)
	testing.expect_value(t, pixel(t, clipped, 0, 50, 50), CLEAR)
}

@(test)
test_a_blur_is_soft_and_ends_with_its_element :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100"><filter id="f"><feGaussianBlur stdDeviation="40"/></filter><g transform="scale(.1)"><rect x="300" y="300" width="400" height="400" fill="#f00" filter="url(#f)"/><rect x="900" y="900" width="100" height="100" fill="#00f"/></g></svg>`
	testing.expect(t, pixel(t, source, 0, 50, 50)[3] > 245)
	edge := pixel(t, source, 0, 30, 50)[3]
	testing.expect(t, edge > 100 && edge < 160)
	testing.expect_value(t, pixel(t, source, 0, 10, 50), CLEAR)
	testing.expect_value(t, pixel(t, source, 0, 95, 95), BLUE)
	bounded := `<svg viewBox="0 0 100 100"><filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="50" height="100"><feGaussianBlur stdDeviation="4"/></filter><rect x="30" y="30" width="40" height="40" fill="#f00" filter="url(#f)"/></svg>`
	near := pixel(t, bounded, 0, 48, 50)[3]
	testing.expect(t, near > 120 && near < 200)
	testing.expect_value(t, pixel(t, bounded, 0, 52, 50), CLEAR)
	sharp, _ := strings.replace(bounded, `"4"`, `"0.1"`, 1, context.temp_allocator)
	testing.expect_value(t, pixel(t, sharp, 0, 48, 50), RED)
	testing.expect_value(t, pixel(t, sharp, 0, 52, 50), CLEAR)
	wide := `<svg viewBox="0 0 100 100"><filter id="f"><feGaussianBlur stdDeviation="2"/></filter><g transform="scale(4 1)"><rect x="10" y="40" width="5" height="20" fill="#f00" filter="url(#f)"/></g></svg>`
	testing.expect(t, pixel(t, wide, 0, 30, 50)[3] > 10)
	testing.expect_value(t, pixel(t, wide, 0, 50, 30), CLEAR)
}

@(test)
test_the_length_of_a_text :: proc(t: ^testing.T) {
	last :: proc(t: ^testing.T, length: string) -> int {
		source := fmt.tprintf(`<svg viewBox="0 0 100 100"><text x="5" y="60" font-size="20"%s>HHH</text></svg>`, length)
		s, ok := open(transmute([]u8)source)
		testing.expect(t, ok)
		defer close(s)
		pixels := make([]u8, 100 * 100 * 4)
		defer delete(pixels)
		draw(s, 0, 100, 100, raw_data(pixels), 400)
		right := 0
		for y in 0 ..< 100 {
			for x in 0 ..< 100 {
				if pixels[(y * 100 + x) * 4 + 3] > 100 {
					right = max(right, x)
				}
			}
		}
		return right
	}
	natural, wide, narrow := last(t, ""), last(t, ` textLength="85"`), last(t, ` textLength="30"`)
	testing.expect(t, wide > 84 && wide <= 90)
	testing.expect(t, narrow > 28 && narrow <= 35 && narrow < natural)
}

@(test)
test_an_inner_drawing_with_no_size_fills_the_one_around_it :: proc(t: ^testing.T) {
	source := `<svg viewBox="0 0 100 100"><svg viewBox="100 0 10 10"><rect x="100" width="5" height="10" fill="#f00"/></svg></svg>`
	testing.expect_value(t, pixel(t, source, 0, 40, 90), RED)
	testing.expect_value(t, pixel(t, source, 0, 60, 90), CLEAR)
	empty := `<svg viewBox="0 0 100 100"><svg viewBox="0 0 0 0"><rect width="100" height="100" fill="#f00"/></svg></svg>`
	testing.expect_value(t, pixel(t, empty, 0, 50, 50), CLEAR)
}

@(test)
test_a_drawing_in_a_drawing :: proc(t: ^testing.T) {
	inner := `<svg viewBox="0 0 10 10"><rect width="20" height="10" fill="#f00"/></svg>`
	encoded := base64.encode(transmute([]u8)inner)
	defer delete(encoded)
	source := fmt.tprintf(`<svg viewBox="0 0 100 100"><image x="20" y="20" width="40" height="40" href="data:image/svg+xml;base64,%s"/></svg>`, encoded)
	testing.expect_value(t, pixel(t, source, 0, 40, 50), RED)
	testing.expect_value(t, pixel(t, source, 0, 70, 50), CLEAR)
	testing.expect_value(t, pixel(t, source, 0, 10, 50), CLEAR)
	outer := base64.encode(transmute([]u8)source)
	defer delete(outer)
	deep := fmt.tprintf(`<svg viewBox="0 0 100 100"><image width="40" height="40" href="data:image/svg+xml;base64,%s"/></svg>`, outer)
	s, ok := open(transmute([]u8)deep)
	testing.expect(t, !ok, "a drawing in a drawing in a drawing")
	close(s)
	full := fmt.tprintf(`<svg viewBox="0 0 100 100"><image x="50%%" width="50%%" height="100%%" href="data:image/svg+xml;base64,%s"/></svg>`, encoded)
	testing.expect_value(t, pixel(t, full, 0, 95, 50), RED)
	testing.expect_value(t, pixel(t, full, 0, 45, 50), CLEAR)
	blurs := strings.repeat(`<rect width="1" height="1" filter="url(#f)"/>`, 20, context.temp_allocator)
	soft := base64.encode(transmute([]u8)fmt.tprintf(`<svg viewBox="0 0 9 9"><filter id="f"><feGaussianBlur stdDeviation="1"/></filter>%s</svg>`, blurs))
	defer delete(soft)
	image := fmt.tprintf(`<image width="9" height="9" href="data:image/svg+xml;base64,%s"/>`, soft)
	many, opened := open(transmute([]u8)fmt.tprintf(`<svg viewBox="0 0 100 100">%s%s</svg>`, image, image))
	testing.expect(t, !opened, "40 blurs in two images")
	close(many)
	metric := fmt.tprintf(`<svg viewBox="0 0 100 100"><image width="10mm" height="9" href="data:image/svg+xml;base64,%s"/></svg>`, encoded)
	other, other_opened := open(transmute([]u8)metric)
	testing.expect(t, !other_opened, "an image in millimeters")
	close(other)
	masks := strings.repeat(`<rect width="1" height="1" mask="url(#m)"/>`, 200, context.temp_allocator)
	masked, masked_opened := open(transmute([]u8)fmt.tprintf(`<svg viewBox="0 0 9 9"><mask id="m"/>%s</svg>`, masks))
	testing.expect(t, !masked_opened, "200 masks")
	close(masked)
	group := `<svg viewBox="0 0 9 9"><defs><g id="m"><rect width="9" height="9"/></g></defs><rect width="9" height="9" %s="url(#m)"/></svg>`
	for key in ([3]string{"mask", "filter", "clip-path"}) {
		source, _ := strings.replace(group, "%s", key, 1, context.temp_allocator)
		wrong, wrong_opened := open(transmute([]u8)source)
		testing.expectf(t, !wrong_opened, "a %s that is a group", key)
		close(wrong)
	}
	for blurred in ([2]bool{false, true}) {
		around := fmt.tprintf(`<svg viewBox="0 0 9 9"><filter id="b"><feGaussianBlur stdDeviation="1"/></filter><g%s>%s</g></svg>`, blurred ? ` filter="url(#b)"` : "", image)
		nested, nested_opened := open(transmute([]u8)around)
		testing.expect_value(t, nested_opened, !blurred)
		close(nested)
	}
}
