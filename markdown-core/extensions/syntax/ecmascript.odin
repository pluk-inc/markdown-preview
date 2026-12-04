// What the grammars of the script languages share: a port of
// `src/languages/lib/ecmascript.js` of the upstream, as far as a ported
// grammar needs it.
package syntax

// `EXTENDED_NUMBER_RE`:
// `([-+]?)(\b0[xX][a-fA-F0-9]+|(\b\d+(\.\d*)?|\.\d+)([eE][-+]?\d+)?)|NaN|[-+]?Infinity`
// A number of the kinds 0x..., 0..., decimal, float, and the names of
// the values that are no number.
extended_number_re :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	// `([-+]?)`: with the sign first, then with no sign. With no sign the
	// rest starts at the sign and cannot match, so the sign is one try.
	start := at
	if text[start] == '-' || text[start] == '+' {
		start += 1
	}
	if end, ok = unsigned_number(text, start); ok {
		return
	}
	if has_at(text, at, "NaN") {
		return at + 3, true
	}
	if has_at(text, start, "Infinity") {
		return start + 8, true
	}
	return at, false
}

// `(\b0[xX][a-fA-F0-9]+|(\b\d+(\.\d*)?|\.\d+)([eE][-+]?\d+)?)`
@(private = "file")
unsigned_number :: proc(text: string, at: int) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	// `\b0[xX][a-fA-F0-9]+`
	if text[at] == '0' && at + 2 < len(text) && (text[at + 1] == 'x' || text[at + 1] == 'X') && is_hex(text[at + 2]) && word_boundary(text, at) {
		end = at + 3
		for end < len(text) && is_hex(text[end]) {
			end += 1
		}
		return end, true
	}
	end = at
	if is_digit(text[at]) {
		// `\b\d+(\.\d*)?`
		if !word_boundary(text, at) {
			return at, false
		}
		for end < len(text) && is_digit(text[end]) {
			end += 1
		}
		if end < len(text) && text[end] == '.' {
			end += 1
			for end < len(text) && is_digit(text[end]) {
				end += 1
			}
		}
	} else if text[at] == '.' && at + 1 < len(text) && is_digit(text[at + 1]) {
		// `\.\d+`
		end = at + 2
		for end < len(text) && is_digit(text[end]) {
			end += 1
		}
	} else {
		return at, false
	}
	// `([eE][-+]?\d+)?`
	if end < len(text) && (text[end] == 'e' || text[end] == 'E') {
		digits := end + 1
		if digits < len(text) && (text[digits] == '-' || text[digits] == '+') {
			digits += 1
		}
		if digits < len(text) && is_digit(text[digits]) {
			for digits < len(text) && is_digit(text[digits]) {
				digits += 1
			}
			end = digits
		}
	}
	return end, true
}

// `EXTENDED_NUMBER_MODE`
EXTENDED_NUMBER_MODE :: proc() -> ^Mode {
	return mode({scope = {.Number}, begin = {match = extended_number_re, first = set("\\d\\-+.NI"), groups = 5}})
}

// The lists of words of the script languages.


ECMASCRIPT_KEYWORDS := [?]string {
	"as", "in", "of", "if", "for", "while", "finally", "var", "new", "function", "do", "return",
	"void", "else", "break", "catch", "instanceof", "with", "throw", "case", "default", "try",
	"switch", "continue", "typeof", "delete", "let", "yield", "const", "class", "debugger", "async",
	"await", "static", "import", "from", "export", "extends", "using",
}

ECMASCRIPT_LITERALS := [?]string {
	"true", "false", "null", "undefined", "NaN", "Infinity",
}

ECMASCRIPT_TYPES := [?]string {
	"Object", "Function", "Boolean", "Symbol", "Math", "Date", "Number", "BigInt", "String", "RegExp",
	"Array", "Float32Array", "Float64Array", "Int8Array", "Uint8Array", "Uint8ClampedArray",
	"Int16Array", "Int32Array", "Uint16Array", "Uint32Array", "BigInt64Array", "BigUint64Array",
	"Set", "Map", "WeakSet", "WeakMap", "ArrayBuffer", "SharedArrayBuffer", "Atomics", "DataView",
	"JSON", "Promise", "Generator", "GeneratorFunction", "AsyncFunction", "Reflect", "Proxy", "Intl",
	"WebAssembly",
}

ECMASCRIPT_ERROR_TYPES := [?]string {
	"Error", "EvalError", "InternalError", "RangeError", "ReferenceError", "SyntaxError", "TypeError",
	"URIError",
}

ECMASCRIPT_BUILT_IN_GLOBALS := [?]string {
	"setInterval", "setTimeout", "clearInterval", "clearTimeout", "require", "exports", "eval",
	"isFinite", "isNaN", "parseFloat", "parseInt", "decodeURI", "decodeURIComponent", "encodeURI",
	"encodeURIComponent", "escape", "unescape",
}

ECMASCRIPT_BUILT_IN_VARIABLES := [?]string {
	"arguments", "this", "super", "console", "window", "document", "localStorage", "sessionStorage",
	"module", "self", "global",
}


// `[A-Za-z$_]`: what a name of the script languages starts with.
is_ident_start :: #force_inline proc "contextless" (b: u8) -> bool {
	return is_letter(b) || b == '$' || b == '_'
}

// `[0-9A-Za-z$_]`
is_ident_part :: #force_inline proc "contextless" (b: u8) -> bool {
	return is_word(b) || b == '$'
}

// `IDENT_RE`: `[A-Za-z$_][0-9A-Za-z$_]*`. Where the name at a place
// ends; -1 for no name.
js_ident_end :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || !is_ident_start(text[at]) {
		return -1
	}
	end := at + 1
	for end < len(text) && is_ident_part(text[end]) {
		end += 1
	}
	return end
}

js_ident_re :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = js_ident_end(text, at)
	return end >= 0 ? end : at, end >= 0
}

// The first bytes of `IDENT_RE`.
JS_IDENT_FIRST :: "A-Za-z$_"
