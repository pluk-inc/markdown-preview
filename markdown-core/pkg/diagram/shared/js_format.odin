// `Number.prototype.toFixed` and `toExponential`, which round the exact decimal value of a
// double half up (not the shortest digits that `String(n)` writes). No upstream file.
package diagram_shared

import "core:math"
import "core:strconv/decimal"
import "core:strings"

// Decimal digits with no leading or trailing zero, and the place of the decimal point: the
// value is 0.`digits` × 10^`point`. Zero has no digits.
Digits :: struct {
	digits: string,
	point:  int,
}

// The exact decimal digits of a finite, non-negative double.
@(private = "file")
exact :: proc(x: f64) -> (d: decimal.Decimal) {
	if x == 0 {
		return
	}
	bits := transmute(u64)x
	exp := int(bits >> 52) & 0x7ff
	mant := bits & (1 << 52 - 1)
	if exp == 0 {
		exp += 1
	} else {
		mant |= 1 << 52
	}
	decimal.assign(&d, mant)
	decimal.shift(&d, exp - 1023 - 52)
	return
}

// Rounds half up at the `nd`th digit (counted from the first digit; none or fewer for a value
// that rounds to zero). The digits past what `Decimal` keeps only matter for a tie, which
// rounding half up does not look at.
@(private = "file")
round_at :: proc(d: decimal.Decimal, nd: int) -> Digits {
	d := d
	digits := string(d.digits[:d.count])
	if nd < 0 || d.count == 0 {
		return {"", d.decimal_point}
	}
	if nd >= d.count {
		return {strings.clone(digits), d.decimal_point}
	}
	if digits[nd] < '5' {
		kept := strings.trim_right(digits[:nd], "0")
		return {strings.clone(kept), d.decimal_point}
	}
	out := make([]byte, nd)
	copy(out, digits[:nd])
	i := nd - 1
	for i >= 0 && out[i] == '9' {
		i -= 1
	}
	if i < 0 {
		return {"1", d.decimal_point + 1}
	}
	out[i] += 1
	return {string(out[:i + 1]), d.decimal_point}
}

// The `p` significant digits of a finite, non-negative x, rounded half up, as `toPrecision(p)`
// finds them.
round_digits :: proc(x: f64, p: int) -> Digits {
	return round_at(exact(x), p)
}

// `x.toFixed(f)`.
to_fixed :: proc(x: f64, f: int) -> string {
	if math.is_nan(x) || abs(x) >= 1e21 {
		return js_number(x)
	}
	if x < 0 {
		return strings.concatenate({"-", to_fixed(-x, f)})
	}
	d := exact(x)
	r := round_at(d, d.decimal_point + f)
	// The integer n of the spec: x × 10^f rounded.
	n: string
	if r.digits == "" {
		n = "0"
	} else {
		n = strings.concatenate({r.digits, strings.repeat("0", r.point + f - len(r.digits))})
	}
	if f == 0 {
		return n
	}
	if len(n) <= f {
		n = strings.concatenate({strings.repeat("0", f + 1 - len(n)), n})
	}
	return strings.concatenate({n[:len(n) - f], ".", n[len(n) - f:]})
}

// `x.toExponential(p)`.
to_exponential :: proc(x: f64, p: int) -> string {
	if math.is_nan(x) || math.is_inf(x) {
		return js_number(x)
	}
	if x < 0 {
		return strings.concatenate({"-", to_exponential(-x, p)})
	}
	digits: string
	e := 0
	if x == 0 {
		digits = strings.repeat("0", p + 1)
	} else {
		r := round_at(exact(x), p + 1)
		digits = strings.concatenate({r.digits, strings.repeat("0", p + 1 - len(r.digits))})
		e = r.point - 1
	}
	b := strings.builder_make()
	strings.write_byte(&b, digits[0])
	if p > 0 {
		strings.write_byte(&b, '.')
		strings.write_string(&b, digits[1:])
	}
	strings.write_string(&b, e >= 0 ? "e+" : "e-")
	strings.write_string(&b, js_int(abs(e)))
	return strings.to_string(b)
}
