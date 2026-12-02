// Port of src/text/measurer.ts.
package diagram_shared

// The upstream's numbers: Bold = 1, Italic = 2, Mono = 4, Sub = 8, Sup = 16, Underline = 32.
// A `bit_set` of this enum has the same bits.
Style_Flag :: enum u8 {
	Bold,
	Italic,
	Mono,
	Sub,
	Sup,
	Underline,
}

Style :: bit_set[Style_Flag;u8]

// Approximate divisor for CSS font-size="smaller".
SMALLER :: 1.2

// A procedure and its data. The port has no canvas: the app gives a measurer that measures
// with the font of the page, and the tests use `METRICS_MEASURER`.
Text_Measurer :: struct {
	width: proc(data: rawptr, text: string, size: f64, style: Style) -> f64,
	data:  rawptr,
	// Styles that `measure` adds to each style it is given: the upstream's closure that calls
	// `measurer.width` with a style added (the monospaced messages of a sequence diagram). A
	// field, not a procedure around the measurer, so the metrics measurer stays one that
	// `break_label` knows and measures a growing text in steps.
	add:   Style,
}

// `measurer.width(text, size, style)`. The host's measurer gets valid UTF-8: U+FFFD for a lone
// surrogate (`usv`).
measure :: #force_inline proc(m: Text_Measurer, text: string, size: f64, style: Style) -> f64 {
	return m.width(m.data, m.width == metrics_width ? text : usv(text), size, style + m.add)
}

@(private = "file")
unpack :: proc "contextless" (packed: string) -> (out: [95]u16) {
	for i in 0 ..< 95 {
		out[i] = u16(parse_base36(packed[i * 2:i * 2 + 2]))
	}
	return
}

// The upstream unpacks the tables on first use; the port does it before main.
@(private = "file")
regular: [95]u16
@(private = "file")
bold: [95]u16

@(init, private = "file")
init_tables :: proc "contextless" () {
	regular = unpack(REGULAR)
	bold = unpack(BOLD)
}

@(private = "file")
is_wide :: proc "contextless" (c: rune) -> bool {
	return(
		(c >= 0x1100 && c <= 0x115f) ||
		(c >= 0x2e80 && c <= 0xa4cf) ||
		(c >= 0xac00 && c <= 0xd7a3) ||
		(c >= 0xf900 && c <= 0xfaff) ||
		(c >= 0xfe30 && c <= 0xfe4f) ||
		(c >= 0xff00 && c <= 0xff60) ||
		(c >= 0xffe0 && c <= 0xffe6) ||
		(c >= 0xd800 && c <= 0xdbff) \
	)
}

@(private = "file")
is_zero_width :: proc "contextless" (c: rune) -> bool {
	return(
		c == 0xad ||
		(c >= 0x300 && c <= 0x36f) ||
		(c >= 0x200b && c <= 0x200f) ||
		(c >= 0xdc00 && c <= 0xdfff) ||
		(c >= 0xfe00 && c <= 0xfe0f) ||
		c == 0xfeff \
	)
}

// Estimates widths from a table of Arial advances. Used where no canvas is available.
//
// The upstream loops over UTF-16 units. A character above U+FFFF is a high surrogate (wide)
// and a low one (no width), so the port counts it as one wide character. A lone surrogate is
// one unit, wide or of no width as its half is.
metrics_width :: proc(data: rawptr, text: string, size: f64, style: Style) -> f64 {
	return metrics_scale(metrics_units(text, style), size, style)
}

// The sum of the advances of `text` in the table: a whole number, so the units of a text are
// the sum of the units of its parts, exactly.
metrics_units :: proc(text: string, style: Style) -> f64 {
	mono := .Mono in style
	table := .Bold in style ? &bold : &regular
	units: f64 = 0
	it := Runes{s = text}
	for c in next_rune(&it) {
		if c < 32 {
			continue
		}
		if c < 127 {
			units += mono ? 600 : f64(table[c - 32])
		} else if c > 0xffff {
			units += mono ? 1200 : 1000
		} else if is_zero_width(c) {
			continue
		} else if is_wide(c) {
			units += mono ? 1200 : 1000
		} else {
			units += mono ? 600 : 580
		}
	}
	return units
}

// The width of `units` of the table at `size`: the end of `metrics_width`.
metrics_scale :: proc(units: f64, size: f64, style: Style) -> f64 {
	eff := style & {.Sub, .Sup} != {} ? size / SMALLER : size
	return (units * eff) / 1000
}

METRICS_MEASURER :: Text_Measurer {
	width = metrics_width,
}

// The upstream measures with a canvas where it has one and keeps a measurer for each pair of
// fonts. The port has no canvas, so this is the metrics measurer: the app passes its own
// measurer in the render options.
default_measurer :: proc(font_family := "sans-serif", mono_family := "monospace") -> Text_Measurer {
	return METRICS_MEASURER
}

// Widths measured before a font finished loading are those of its fallback. The port keeps
// no widths, so there is nothing to forget.
forget_text_widths :: proc() {}
