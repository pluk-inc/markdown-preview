// The numbers of Java, which the grammars of Java and of Kotlin share: a
// port of `src/languages/lib/java.js` of the upstream.
//
// The parts of its expressions: `decimalDigits` is `[0-9](_*[0-9])*`,
// `frac` is `\.(decimalDigits)`, and `hexDigits` is
// `[0-9a-fA-F](_*[0-9a-fA-F])*`. A run of digits ends after a digit; an
// expression never gives digits of a run back, as what comes after a run
// in each of them is no digit and no "_".
package syntax

// `[0-9](_*[0-9])*` from a place, for the digits of a base: where it
// ends; the place itself for none.
@(private = "file")
digits_end :: proc "contextless" (text: string, at: int, digits := Digits.Decimal) -> int {
	if at >= len(text) || !is_digit_of(text[at], digits) {
		return at
	}
	return more_digit_runs_end(text, at + 1, digits)
}

// `[fFdD]?\b` after a digit: with the letter there must be no word
// character after it, and with no letter none after the digit.
@(private = "file")
float_tail :: proc "contextless" (text: string, at: int) -> (end: int, ok: bool) {
	end = at
	if end < len(text) {
		switch text[end] {
		case 'f', 'F', 'd', 'D':
			end += 1
		}
	}
	return end, end >= len(text) || !is_word(text[end])
}

// `[lL]?\b` after a digit.
@(private = "file")
long_tail :: proc "contextless" (text: string, at: int) -> (end: int, ok: bool) {
	end = at
	if end < len(text) && (text[end] == 'l' || text[end] == 'L') {
		end += 1
	}
	return end, end >= len(text) || !is_word(text[end])
}

// `[eE][+-]?(decimalDigits)[fFdD]?\b`, or with `letter` "p" the same
// with `[pP]`: the exponent of a number, which must be there.
@(private = "file")
exponent_tail :: proc "contextless" (text: string, at: int, letter: u8) -> (end: int, ok: bool) {
	if at >= len(text) || lower(text[at]) != letter {
		return at, false
	}
	sign := at + 1
	if sign < len(text) && (text[sign] == '+' || text[sign] == '-') {
		sign += 1
	}
	digits := digits_end(text, sign)
	if digits == sign {
		return at, false
	}
	return float_tail(text, digits)
}

// `\b` and a digit at a place.
@(private = "file")
number_start :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	return at < len(text) && is_digit(text[at]) && word_boundary(text, at)
}

// `\b0[xX]` or `\b0[bB]` at a place; the letter is `letter`.
@(private = "file")
based_start :: #force_inline proc "contextless" (text: string, at: int, letter: u8) -> bool {
	return at + 1 < len(text) && text[at] == '0' && lower(text[at + 1]) == letter && word_boundary(text, at)
}

// DecimalFloatingPointLiteral including ExponentPart:
// `(\b(decimalDigits)((frac)|\.)?|(frac))[eE][+-]?(decimalDigits)[fFdD]?\b`
@(private = "file")
decimal_float_exponent :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	whole: int
	if number_start(text, at) {
		whole = digits_end(text, at)
		if whole < len(text) && text[whole] == '.' {
			// A fraction, or the dot alone.
			whole = max(digits_end(text, whole + 1), whole + 1)
		}
	} else if at < len(text) && text[at] == '.' {
		whole = digits_end(text, at + 1)
		if whole == at + 1 {
			return at, false
		}
	} else {
		return at, false
	}
	end, ok = exponent_tail(text, whole, 'e')
	return ok ? end : at, ok
}

// excluding ExponentPart:
// `\b(decimalDigits)((frac)[fFdD]?\b|\.([fFdD]\b)?)`
// When the text after a fraction does not fit, the number is the digits
// and the dot.
@(private = "file")
decimal_float :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !number_start(text, at) {
		return at, false
	}
	dot := digits_end(text, at)
	if dot >= len(text) || text[dot] != '.' {
		return at, false
	}
	if fraction := digits_end(text, dot + 1); fraction > dot + 1 {
		if end, ok = float_tail(text, fraction); ok {
			return
		}
	}
	end = dot + 1
	if end < len(text) {
		switch text[end] {
		case 'f', 'F', 'd', 'D':
			if end + 1 >= len(text) || !is_word(text[end + 1]) {
				end += 1
			}
		}
	}
	return end, true
}

// `(frac)[fFdD]?\b`
@(private = "file")
fraction_float :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '.' {
		return at, false
	}
	fraction := digits_end(text, at + 1)
	if fraction == at + 1 {
		return at, false
	}
	end, ok = float_tail(text, fraction)
	return ok ? end : at, ok
}

// `\b(decimalDigits)[fFdD]\b`
@(private = "file")
suffix_float :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !number_start(text, at) {
		return at, false
	}
	end = digits_end(text, at)
	if end >= len(text) {
		return at, false
	}
	switch text[end] {
	case 'f', 'F', 'd', 'D':
		end += 1
		if end >= len(text) || !is_word(text[end]) {
			return end, true
		}
	}
	return at, false
}

// HexadecimalFloatingPointLiteral:
// `\b0[xX]((hexDigits)\.?|(hexDigits)?\.(hexDigits))[pP][+-]?(decimalDigits)[fFdD]?\b`
@(private = "file")
hex_float :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !based_start(text, at, 'x') {
		return at, false
	}
	whole := digits_end(text, at + 2, .Hex)
	if whole > at + 2 {
		// `(hexDigits)\.?`
		dot := whole
		if dot < len(text) && text[dot] == '.' {
			dot += 1
		}
		if end, ok = exponent_tail(text, dot, 'p'); ok {
			return
		}
	}
	// `(hexDigits)?\.(hexDigits)`
	if whole < len(text) && text[whole] == '.' {
		if fraction := digits_end(text, whole + 1, .Hex); fraction > whole + 1 {
			if end, ok = exponent_tail(text, fraction, 'p'); ok {
				return
			}
		}
	}
	return at, false
}

// DecimalIntegerLiteral: `\b(0|[1-9](_*[0-9])*)[lL]?\b`
@(private = "file")
decimal_integer :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !number_start(text, at) {
		return at, false
	}
	end, ok = long_tail(text, text[at] == '0' ? at + 1 : more_digit_runs_end(text, at + 1, .Decimal))
	return ok ? end : at, ok
}

// HexIntegerLiteral: `\b0[xX](hexDigits)[lL]?\b`
@(private = "file")
hex_integer :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !based_start(text, at, 'x') {
		return at, false
	}
	digits := digits_end(text, at + 2, .Hex)
	if digits == at + 2 {
		return at, false
	}
	end, ok = long_tail(text, digits)
	return ok ? end : at, ok
}

// OctalIntegerLiteral: `\b0(_*[0-7])*[lL]?\b`
@(private = "file")
octal_integer :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !number_start(text, at) || text[at] != '0' {
		return at, false
	}
	end, ok = long_tail(text, more_digit_runs_end(text, at + 1, .Octal))
	return ok ? end : at, ok
}

// BinaryIntegerLiteral: `\b0[bB][01](_*[01])*[lL]?\b`
@(private = "file")
binary_integer :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !based_start(text, at, 'b') {
		return at, false
	}
	digits := digits_end(text, at + 2, .Binary)
	if digits == at + 2 {
		return at, false
	}
	end, ok = long_tail(text, digits)
	return ok ? end : at, ok
}

// `NUMERIC`: a number of Java.
JAVA_NUMERIC :: proc() -> ^Mode {
	return mode(
		{
			scope = {.Number},
			variants = variants(
				{begin = {match = decimal_float_exponent, first = set("\\d.")}},
				{begin = {match = decimal_float, first = set("\\d")}},
				{begin = {match = fraction_float, first = set(".")}},
				{begin = {match = suffix_float, first = set("\\d")}},
				{begin = {match = hex_float, first = set("0")}},
				{begin = {match = decimal_integer, first = set("\\d")}},
				{begin = {match = hex_integer, first = set("0")}},
				{begin = {match = octal_integer, first = set("0")}},
				{begin = {match = binary_integer, first = set("0")}},
			),
		},
	)
}
