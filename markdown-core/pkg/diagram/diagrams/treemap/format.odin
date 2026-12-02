// Port of src/diagrams/treemap/format.ts.
package diagram_treemap

import "core:math"
import "core:strings"
import shared "../../shared"

// The parts of d3-format's specifier that treemap values use: an optional `$`, `,` for thousands
// separators, a precision, and a type of `f`, `%`, `d`, `e` or none. Fill, alignment and width are
// read and ignored. Anything else falls back to the default, `,`.
//
// const RE_SPEC = /^(?:.?[<>=^])?([-+( ])?(\$)?0?\d*(,)?(?:\.(\d+))?(~)?([a-zA-Z%])?$/;
//
// Each part is a class of its own, so the first way to read the text is the only one: the fill
// and the alignment take two characters when the second is an alignment, else one when the first
// is. `.` reads one UTF-16 unit, which a character outside the BMP is not.
Spec :: struct {
	sign:      string,
	dollar:    bool,
	comma:     bool,
	precision: Maybe(string),
	trim:      bool,
	type:      string,
}

@(private = "file")
is_align :: proc "contextless" (c: u8) -> bool {
	return c == '<' || c == '>' || c == '=' || c == '^'
}

@(private = "file")
RE_SPEC :: proc(spec: string) -> (m: Spec, ok: bool) {
	p := 0
	if len(spec) > 0 {
		r, w := shared.decode_at(spec, 0)
		// `.` is one unit that is not a line terminator.
		one := !shared.is_line_end(r) && (r < 0x10000 || shared.is_surrogate_at(spec, 0))
		if one && w < len(spec) && is_align(spec[w]) {
			p = w + 1
		} else if is_align(spec[0]) {
			p = 1
		}
	}
	if p < len(spec) && (spec[p] == '-' || spec[p] == '+' || spec[p] == '(' || spec[p] == ' ') {
		m.sign = spec[p:p + 1]
		p += 1
	}
	if p < len(spec) && spec[p] == '$' {
		m.dollar = true
		p += 1
	}
	if p < len(spec) && spec[p] == '0' {
		p += 1
	}
	for p < len(spec) && spec[p] >= '0' && spec[p] <= '9' {
		p += 1
	}
	if p < len(spec) && spec[p] == ',' {
		m.comma = true
		p += 1
	}
	if p + 1 < len(spec) && spec[p] == '.' && spec[p + 1] >= '0' && spec[p + 1] <= '9' {
		q := p + 1
		for q < len(spec) && spec[q] >= '0' && spec[q] <= '9' {
			q += 1
		}
		m.precision = spec[p + 1:q]
		p = q
	}
	if p < len(spec) && spec[p] == '~' {
		m.trim = true
		p += 1
	}
	if p < len(spec) {
		c := spec[p]
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '%' {
			m.type = spec[p:p + 1]
			p += 1
		}
	}
	return m, p == len(spec)
}

@(private = "file")
group :: proc(digits: string) -> string {
	out := ""
	for i := len(digits); i > 0; i -= 3 {
		part := digits[max(0, i - 3):i]
		out = out != "" ? strings.concatenate({part, ",", out}) : part
	}
	return out
}

Formatter :: struct {
	plus:      bool,
	comma:     bool,
	dollar:    bool,
	trim:      bool,
	precision: Maybe(f64),
	type:      string,
}

formatter :: proc(spec: string) -> Formatter {
	// Mermaid documents `$0,0` for a dollar amount with thousands separators.
	m, ok := RE_SPEC(spec == "$0,0" ? "$," : spec)
	if !ok {
		m, _ = RE_SPEC(",")
	}
	f := Formatter {
		plus   = m.sign == "+",
		comma  = m.comma,
		dollar = m.dollar,
		trim   = m.trim,
		type   = m.type,
	}
	if digits, has := m.precision.?; has {
		f.precision = min(shared.js_string_to_number(digits), 20)
	}
	return f
}

// `String(Number(x.toPrecision(p)))` for a finite, non-negative x: the number of `p` significant
// digits nearest to x, half up, as text.
@(private = "file")
precise :: proc(x: f64, p: int) -> string {
	if x == 0 {
		return "0"
	}
	r := shared.round_digits(x, p)
	return shared.js_number(shared.js_string_to_number(strings.concatenate({r.digits, "e", shared.js_int(r.point - len(r.digits))})))
}

// The upstream's formatter is a closure over its spec; the port keeps the spec in `Formatter`.
format :: proc(f: Formatter, value: f64) -> string {
	abs := math.abs(value)
	body: string
	suffix := ""
	if f.type == "f" {
		body = shared.to_fixed(abs, int(f.precision.? or_else 6))
	} else if f.type == "%" {
		body = shared.to_fixed(abs * 100, int(f.precision.? or_else 6))
		suffix = "%"
	} else if f.type == "d" {
		body = shared.to_fixed(shared.js_round(abs), 0)
	} else if f.type == "e" {
		body = shared.to_exponential(abs, int(f.precision.? or_else 6))
	} else {
		body = precise(abs, int(max(1, f.precision.? or_else 12)))
	}

	if f.trim && strings.contains(body, ".") && !strings.contains(body, "e") {
		// body.replace(/\.?0+$/, '')
		end := len(body)
		for end > 0 && body[end - 1] == '0' {
			end -= 1
		}
		if end < len(body) {
			if end > 0 && body[end - 1] == '.' {
				end -= 1
			}
			body = body[:end]
		}
	}
	if f.comma && !strings.contains(body, "e") {
		dot := strings.index_byte(body, '.')
		body = dot == -1 ? group(body) : strings.concatenate({group(body[:dot]), body[dot:]})
	}
	return strings.concatenate({value < 0 ? "-" : f.plus ? "+" : "", f.dollar ? "$" : "", body, suffix})
}
