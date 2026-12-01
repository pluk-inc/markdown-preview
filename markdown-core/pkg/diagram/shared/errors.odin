// Port of src/errors.ts.
package diagram_shared

import "core:strings"

// `Plain` is a JavaScript `Error` that is not the upstream error class: a message with no
// code, which a caller wraps in an error of its own (the YAML reader's errors are this).
Error_Code :: enum u8 {
	Plain,
	Unsupported_Diagram,
	Syntax,
	Semantic,
	Limit,
}

// The code as the upstream writes it.
ERROR_CODE_NAMES := [Error_Code]string {
	.Plain               = "",
	.Unsupported_Diagram = "unsupported-diagram",
	.Syntax              = "syntax",
	.Semantic            = "semantic",
	.Limit               = "limit",
}

Error :: struct {
	message:      string,
	code:         Error_Code,
	type:         Maybe(string),
	mermaid_type: Maybe(string),
	line:         int,
	column:       int,
	snippet:      string,
}

Error_Info :: struct {
	type:         Maybe(string),
	mermaid_type: Maybe(string),
	line:         int,
	column:       int,
	snippet:      string,
}

new_error :: proc(message: string, code := Error_Code.Syntax, info := Error_Info{}) -> ^Error {
	e := new(Error)
	e^ = Error {
		message      = message,
		code         = code,
		type         = info.type,
		mermaid_type = info.mermaid_type,
		line         = info.line,
		column       = info.column,
		snippet      = info.snippet,
	}
	return e
}

// Input range [from, to) replaced by `length` output characters.
//
// All offsets here are JavaScript indexes (UTF-16 units), as in the upstream, because the
// column of an error is counted in them. A caller that holds a byte offset converts it with
// `utf16_index`.
Edit :: struct {
	from, to, length: int,
}

// The upstream takes a pattern and finds its matches. The port takes the byte ranges of the
// matches, which the caller's matcher found (in order, not overlapping), and gives the edits
// in UTF-16 units. `length` is in units.
replacements :: proc(text: string, matches: [][2]int, length: int) -> []Edit {
	out := make([]Edit, len(matches))
	byte_at, unit_at := 0, 0
	for m, i in matches {
		unit_at += utf16_len(text[byte_at:m[0]])
		from := unit_at
		unit_at += utf16_len(text[m[0]:m[1]])
		byte_at = m[1]
		out[i] = {from, unit_at, length}
	}
	return out
}

@(private = "file")
step_input :: proc "contextless" (edits: []Edit, at: int) -> int {
	shift := 0
	for e in edits {
		start := e.from - shift
		if at < start {
			break
		}
		if at < start + e.length {
			return e.from + min(at - start, e.to - e.from - 1)
		}
		shift += e.to - e.from - e.length
	}
	return at + shift
}

input_offset :: proc "contextless" (steps: [][]Edit, at: int) -> int {
	at := at
	for s := len(steps) - 1; s >= 0; s -= 1 {
		at = step_input(steps[s], at)
	}
	return at
}

Origin :: struct {
	parsed: string,
	find:   proc(data: rawptr, offset: int) -> (source: string, at: int),
	data:   rawptr,
}

// Set while a parse runs. A package variable, as in the upstream, but one for each thread, so
// that renders on two threads do not share it.
@(thread_local)
origin: Maybe(Origin)

// Report positions in the original source while `run` parses. The port has no closures:
// `locating_in(next)` starts it, and the end of the caller's scope restores the outer one.
@(deferred_out = locating_in_end)
locating_in :: proc(next: Origin) -> (outer: Maybe(Origin)) {
	outer = origin
	origin = next
	return
}

locating_in_end :: proc(outer: Maybe(Origin)) {
	origin = outer
}

// Maps only when `src` is exactly the text being parsed.
written :: proc(src: string, offset: int) -> (source: string, at: int) {
	if o, ok := origin.?; ok && src == o.parsed {
		return o.find(o.data, offset)
	}
	return src, offset
}

Location :: struct {
	line:    int,
	column:  int,
	snippet: string,
}

locate :: proc(src: string, offset: int) -> Location {
	src, offset := src, offset
	// Keep EOF errors on the last content line.
	end := utf16_len(js_trim_end(src))
	if end > 0 && offset >= end {
		src, offset = written(src, end - 1)
		offset += 1
	} else {
		src, offset = written(src, offset)
	}
	at := utf16_offset(src, offset)
	line := 1
	line_start := 0
	for i := strings.index_byte(src, '\n'); i != -1 && i < at; {
		line += 1
		line_start = i + 1
		next := strings.index_byte(src[i + 1:], '\n')
		i = next == -1 ? -1 : i + 1 + next
	}
	line_end := strings.index_byte(src[at:], '\n')
	line_end = line_end == -1 ? len(src) : at + line_end
	column := offset - utf16_index(src, line_start) + 1
	text := src[line_start:line_end]
	b := strings.builder_make()
	strings.write_string(&b, text)
	strings.write_byte(&b, '\n')
	for _ in 0 ..< column - 1 {
		strings.write_byte(&b, '-')
	}
	strings.write_byte(&b, '^')
	return {line, column, strings.to_string(b)}
}

syntax_error :: proc(type: string, src: string, offset: int, detail: string, lexical := false) -> ^Error {
	loc := locate(src, offset)
	line := js_number(f64(loc.line))
	head :=
		lexical ? strings.concatenate({"Lexical error on line ", line, ". Unrecognized text."}) : strings.concatenate({"Parse error on line ", line, ":"})
	message :=
		lexical ? strings.concatenate({head, "\n", loc.snippet}) : strings.concatenate({head, "\n", loc.snippet, "\n", detail})
	return new_error(message, .Syntax, {type = type, line = loc.line, column = loc.column, snippet = loc.snippet})
}
