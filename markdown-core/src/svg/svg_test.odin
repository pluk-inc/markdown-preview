package svg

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
		`<svg viewBox="0 0 10 10"><text x="1" y="5">a</text></svg>`,
		`<svg viewBox="0 0 10 10"><path d="M1 1 A5 5 0 0 1 9 9" fill="#000000"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" style="fill:red"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="currentColor"/></svg>`,
		`<svg viewBox="0 0 10 10"><defs><mask id="m" maskUnits="userSpaceOnUse" maskContentUnits="userSpaceOnUse"><rect width="5" height="5" fill="#fff"/></mask></defs><rect mask="url(#m)" width="5" height="5" fill="#000"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="#000" stroke-dasharray="1 2"/></svg>`,
		`<svg viewBox="0 0 10 10"><use href="#a"/></svg>`,
		`<svg width="10" height="10"><rect width="5" height="5" fill="#000"/></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="#000"><animate attributeName="fill" dur="1s" values="#000;#fff"/></rect></svg>`,
		// A mask in a mask, which can be the same mask with no end.
		`<svg viewBox="0 0 10 10"><defs><mask id="m" maskUnits="userSpaceOnUse" mask-type="alpha"><g mask="url(#m)"><rect width="5" height="5" fill="#000"/></g></mask></defs><rect mask="url(#m)" width="5" height="5" fill="#000"/></svg>`,
		// A gradient in parts of its shape (it says no units).
		`<svg viewBox="0 0 10 10"><defs><linearGradient id="g"><stop offset="0" stop-color="#000"/></linearGradient></defs><rect width="5" height="5" fill="url(#g)"/></svg>`,
		// A shape of a clip path with a transform.
		`<svg viewBox="0 0 10 10"><defs><clipPath id="c"><rect width="5" height="5" transform="translate(3,0)"/></clipPath></defs><rect clip-path="url(#c)" width="9" height="9" fill="#000"/></svg>`,
		// Times with no loop that the code plays.
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="#000"><animate attributeName="x" dur="1e100s" begin="0s" values="0;5" repeatCount="indefinite"/></rect></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="#000"><animate attributeName="x" dur="2s" begin="0s" values="0;5" repeatCount="indefinite"/><animate attributeName="y" dur="0.7s" begin="0s" values="0;5" repeatCount="indefinite"/></rect></svg>`,
		`<svg viewBox="0 0 10 10"><rect width="5" height="5" fill="#000"><animate attributeName="x" dur="2s" begin="0s" values="0;5" repeatCount="indefinite"/><animate attributeName="y" dur="1s" begin="0s" values="0;5" fill="freeze"/></rect></svg>`,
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
