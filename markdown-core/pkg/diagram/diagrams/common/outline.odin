// Port of src/diagrams/common/outline.ts.
package diagram_common

import "core:strings"
import shared "../../shared"

// The indented outline grammar that Mermaid's mindmap and kanban diagrams share.
// Kanban adds `@{ ... }` metadata after a node and keeps `@` out of node ids.

// The upstream's `const enum T`: the token types, numbered from 0 as there.
Outline_T :: enum u8 {
	END,
	ERROR,
	SPACELINE,
	NL,
	EOF,
	KEYWORD,
	SPACELIST,
	ICON,
	CLASS,
	NODE_DSTART,
	NODE_ID,
	NODE_DESCR,
	NODE_DEND,
	SHAPE_DATA,
}

// As the generated parser prints them. It has no name for the end of input and prints its number.
@(private = "file")
NAMES := [Outline_T]string {
	.END         = "1",
	.ERROR       = "INVALID",
	.SPACELINE   = "SPACELINE",
	.NL          = "NL",
	.EOF         = "EOF",
	.KEYWORD     = "",
	.SPACELIST   = "SPACELIST",
	.ICON        = "ICON",
	.CLASS       = "CLASS",
	.NODE_DSTART = "NODE_DSTART",
	.NODE_ID     = "NODE_ID",
	.NODE_DESCR  = "NODE_DESCR",
	.NODE_DEND   = "NODE_DEND",
	.SHAPE_DATA  = "SHAPE_DATA",
}

token_name :: proc "contextless" (type: Outline_T, kanban: bool) -> string {
	return type == .KEYWORD ? (kanban ? "KANBAN" : "MINDMAP") : NAMES[type]
}

// `starts` are byte offsets in `src`; `parse_outline` turns one into UTF-16 units for an error.
Outline_Tokens :: struct {
	types:  [dynamic]Outline_T,
	texts:  [dynamic]string,
	starts: [dynamic]int,
}

Node_Types :: struct {
	DEFAULT:      int,
	NO_BORDER:    int,
	ROUNDED_RECT: int,
	RECT:         int,
	CIRCLE:       int,
	CLOUD:        int,
	BANG:         int,
	HEXAGON:      int,
}

NODE_TYPE :: Node_Types {
	DEFAULT      = 0,
	NO_BORDER    = 0,
	ROUNDED_RECT = 1,
	RECT         = 2,
	CIRCLE       = 3,
	CLOUD        = 4,
	BANG         = 5,
	HEXAGON      = 6,
}

// Any opening delimiter pairs with any closing one, as in Mermaid.
get_type :: proc(start: string, end: string) -> int {
	switch start {
	case "[":
		return NODE_TYPE.RECT
	case "(":
		return end == ")" ? NODE_TYPE.ROUNDED_RECT : NODE_TYPE.CLOUD
	case "((":
		return NODE_TYPE.CIRCLE
	case ")":
		return NODE_TYPE.CLOUD
	case "))":
		return NODE_TYPE.BANG
	case "{{":
		return NODE_TYPE.HEXAGON
	case:
		return NODE_TYPE.DEFAULT
	}
}

// The `{ icon?, class? }` of `decorateNode`.
Decoration :: struct {
	icon:  Maybe(string),
	class: Maybe(string),
}

// The upstream's interface: a database's procedures and its data. `get_type` may be nil, for
// `get_type` above (which both databases use). `add_node` returns the error that the
// upstream's throws.
Outline_Db :: struct {
	data:          rawptr,
	get_type:      proc(start: string, end: string) -> int,
	add_node:      proc(data: rawptr, level: int, id: string, descr: string, type: int, shape_data: Maybe(string)) -> ^shared.Error,
	decorate_node: proc(data: rawptr, decoration: Decoration),
}

@(private = "file")
S :: enum u8 {
	INITIAL,
	CLASS,
	ICON,
	NODE,
	NSTR,
	NSTR2,
	DATA,
	DATA_STR,
}

// const RE_SPACE = /\s+/y;
@(private = "file")
RE_SPACE :: proc(src: string, from: int) -> int {
	end := shared.skip_spaces(src, from)
	return end > from ? end : -1
}

// const RE_LINE = /.+/y;
@(private = "file")
RE_LINE :: proc(src: string, from: int) -> int {
	end := from
	for end < len(src) {
		r, w := shared.decode_at(src, end)
		if shared.is_line_end(r) {
			break
		}
		end += w
	}
	return end > from ? end : -1
}

// One or more bytes that are not in `set`, from `from`: a negated class of ASCII characters.
@(private = "file")
run_outside :: proc(src: string, from: int, set: string) -> int {
	end := from
	for end < len(src) && strings.index_byte(set, src[end]) < 0 {
		end += 1
	}
	return end > from ? end : -1
}

// const RE_ID = /[^([\n){}]+/y;
@(private = "file")
RE_ID :: proc(src: string, from: int) -> int {
	return run_outside(src, from, "([\n){}")
}

// const RE_ID_KANBAN = /[^([\n){}@]+/y;
@(private = "file")
RE_ID_KANBAN :: proc(src: string, from: int) -> int {
	return run_outside(src, from, "([\n){}@")
}

// const RE_DESCR = /[^)\](}]+/y;
@(private = "file")
RE_DESCR :: proc(src: string, from: int) -> int {
	return run_outside(src, from, ")](}")
}

// const RE_MD = /[^`"]+/y;
@(private = "file")
RE_MD :: proc(src: string, from: int) -> int {
	return run_outside(src, from, "`\"")
}

// const RE_DATA = /[^}^"]+/y;
@(private = "file")
RE_DATA :: proc(src: string, from: int) -> int {
	return run_outside(src, from, "}^\"")
}

// .replace(/\n\s*/g, '<br/>')
@(private = "file")
RE_BR :: proc(text: string) -> string {
	if strings.index_byte(text, '\n') < 0 {
		return text
	}
	b := strings.builder_make(0, len(text) + 8)
	for i := 0; i < len(text); {
		if text[i] == '\n' {
			strings.write_string(&b, "<br/>")
			i = shared.skip_spaces(text, i + 1)
			continue
		}
		strings.write_byte(&b, text[i])
		i += 1
	}
	return strings.to_string(b)
}

// Jison's case-insensitive flag folds ASCII letters only.
@(private = "file")
letters :: proc "contextless" (src: string, p: int, word: string) -> bool {
	for k in 0 ..< len(word) {
		if p + k >= len(src) || src[p + k] | 32 != word[k] {
			return false
		}
	}
	return true
}

// The byte at `at`, as `charCodeAt` compares it with ASCII; -1 past the end.
@(private = "file")
code_at :: #force_inline proc "contextless" (src: string, at: int) -> int {
	return at >= 0 && at < len(src) ? int(src[at]) : -1
}

tokenize_outline :: proc(src: string, kanban: bool) -> Outline_Tokens {
	n := len(src)
	out := Outline_Tokens {
		types  = make([dynamic]Outline_T),
		texts  = make([dynamic]string),
		starts = make([dynamic]int),
	}
	keyword := kanban ? "kanban" : "mindmap"
	re_id := kanban ? RE_ID_KANBAN : RE_ID
	state := S.INITIAL
	p := 0
	next_break := -1

	put :: proc(out: ^Outline_Tokens, p: ^int, type: Outline_T, text: string, end: int) {
		append(&out.types, type)
		append(&out.texts, text)
		append(&out.starts, p^)
		p^ = end
	}
	emit :: proc(out: ^Outline_Tokens, src: string, p: ^int, state: ^S, type: Outline_T, end: int, next: S) {
		put(out, p, type, src[p^:end], end)
		state^ = next
	}
	up_to :: proc(src: string, p: int, ch: byte) -> int {
		e := strings.index_byte(src[p:], ch)
		return e == -1 ? len(src) : p + e
	}

	for p < n {
		c := code_at(src, p)
		d := code_at(src, p + 1)
		e: int
		if state == .INITIAL {
			w := c <= 32 || c >= 160 ? max(RE_SPACE(src, p), p) : p
			if kanban && c == 64 && d == 123 {
				put(&out, &p, .SHAPE_DATA, "", p + 2)
				state = .DATA
			} else if code_at(src, w) == 37 && code_at(src, w + 1) == 37 {
				emit(&out, src, &p, &state, .SPACELINE, RE_LINE(src, w), .INITIAL)
			} else if w > p {
				if next_break < p {
					next_break = up_to(src, p, '\n')
				}
				if next_break >= w {
					emit(&out, src, &p, &state, .SPACELIST, w, .INITIAL)
				} else if e = strings.last_index_byte(src[:w], '\n'); e > p {
					emit(&out, src, &p, &state, .SPACELINE, e + 1, .INITIAL)
				} else {
					emit(&out, src, &p, &state, .NL, p + 1, .INITIAL)
				}
			} else if letters(src, p, keyword) && !shared.is_word(shared.rune_at(src, p + len(keyword))) {
				emit(&out, src, &p, &state, .KEYWORD, p + len(keyword), .INITIAL)
			} else if c == 58 && d == 58 && code_at(src, p + 2) == 58 {
				p += 3
				state = .CLASS
			} else if c == 58 && d == 58 && letters(src, p + 2, "icon") && code_at(src, p + 6) == 40 {
				p += 7
				state = .ICON
			} else if (c == 45 && d == 41) || (c == 40 && (d == 45 || d == 40)) || ((c == 41 || c == 123) && d == c) {
				emit(&out, src, &p, &state, .NODE_DSTART, p + 2, .NODE)
			} else if c == 41 || c == 40 || c == 91 {
				emit(&out, src, &p, &state, .NODE_DSTART, p + 1, .NODE)
			} else if e = re_id(src, p); e != -1 {
				emit(&out, src, &p, &state, .NODE_ID, e, .INITIAL)
			} else {
				break
			}
		} else if state == .NODE {
			if c == 34 {
				state = d == 96 ? .NSTR2 : .NSTR
				p += d == 96 ? 2 : 1
			} else if c == 41 || c == 40 {
				emit(&out, src, &p, &state, .NODE_DEND, d == c || (c == 40 && d == 45) ? p + 2 : p + 1, .INITIAL)
			} else if c == 93 {
				emit(&out, src, &p, &state, .NODE_DEND, p + 1, .INITIAL)
			} else if (c == 125 && d == 125) || (c == 45 && d == 41) {
				emit(&out, src, &p, &state, .NODE_DEND, p + 2, .INITIAL)
			} else {
				// A lone closing brace takes the rest of its line as text.
				emit(&out, src, &p, &state, .NODE_DESCR, c == 125 ? RE_LINE(src, p) : RE_DESCR(src, p), .NODE)
			}
		} else if state == .NSTR {
			if c == 34 {
				p += 1
				state = .NODE
			} else {
				emit(&out, src, &p, &state, .NODE_DESCR, up_to(src, p, '"'), .NSTR)
			}
		} else if state == .NSTR2 {
			if c == 96 && d == 34 {
				p += 2
				state = .NODE
			} else if e = RE_MD(src, p); e != -1 {
				emit(&out, src, &p, &state, .NODE_DESCR, e, .NSTR2)
			} else {
				break
			}
		} else if state == .CLASS {
			if e = RE_LINE(src, p); e != -1 {
				emit(&out, src, &p, &state, .CLASS, e, .INITIAL)
			} else if c == 10 {
				p += 1
				state = .INITIAL
			} else {
				break
			}
		} else if state == .ICON {
			if c == 41 {
				p += 1
				state = .INITIAL
			} else {
				emit(&out, src, &p, &state, .ICON, up_to(src, p, ')'), .ICON)
			}
		} else if state == .DATA {
			if c == 34 {
				emit(&out, src, &p, &state, .SHAPE_DATA, p + 1, .DATA_STR)
			} else if c == 125 {
				p += 1
				state = .INITIAL
			} else if e = RE_DATA(src, p); e != -1 {
				emit(&out, src, &p, &state, .SHAPE_DATA, e, .DATA)
			} else {
				break
			}
		} else if c == 34 {
			emit(&out, src, &p, &state, .SHAPE_DATA, p + 1, .DATA)
		} else {
			e = up_to(src, p, '"')
			put(&out, &p, .SHAPE_DATA, RE_BR(src[p:e]), e)
		}
	}

	if p < n {
		put(&out, &p, .ERROR, "", p)
	} else {
		if state == .INITIAL {
			put(&out, &p, .EOF, "", n)
		}
		put(&out, &p, .END, "", n)
	}
	return out
}

@(private = "file")
STOP :: "'SPACELINE', 'NL', 'EOF'"
@(private = "file")
START :: bit_set[Outline_T]{.SPACELINE, .SPACELIST, .ICON, .CLASS, .NODE_DSTART, .NODE_ID}

@(private = "file")
is_stop :: proc "contextless" (type: Outline_T) -> bool {
	return type == .SPACELINE || type == .NL || type == .EOF
}

// Makes the calls on `db` that the grammar's actions make, in the same order, and reports
// errors in the state where the generated parser would.
parse_outline :: proc(src: string, db: Outline_Db, kanban: bool) -> ^shared.Error {
	diagram := kanban ? "kanban" : "mindmap"
	tokens := tokenize_outline(src, kanban)
	types := tokens.types[:]
	texts := tokens.texts[:]
	starts := tokens.starts[:]
	data := kanban ? ", 'SHAPE_DATA'" : ""
	get := db.get_type != nil ? db.get_type : get_type
	i := 0

	fail :: proc(diagram, src: string, types: []Outline_T, starts: []int, i: int, kanban: bool, expected: string) -> ^shared.Error {
		t := types[i]
		at := shared.utf16_index(src, starts[i])
		if t == .ERROR {
			return shared.syntax_error(diagram, src, at, "", true)
		}
		return shared.syntax_error(diagram, src, at, strings.concatenate({"Expecting ", expected, ", got '", token_name(t, kanban), "'"}))
	}

	keyword := strings.concatenate({"'", token_name(.KEYWORD, kanban), "'"})
	if types[i] == .SPACELINE {
		i += 1
		for types[i] == .SPACELINE || types[i] == .NL {
			i += 1
		}
		if types[i] != .KEYWORD {
			return fail(diagram, src, types, starts, i, kanban, strings.concatenate({"'SPACELINE', 'NL', ", keyword}))
		}
	} else if types[i] != .KEYWORD {
		return fail(diagram, src, types, starts, i, kanban, strings.concatenate({"'SPACELINE', ", keyword}))
	}
	i += 1
	first := "'SPACELINE', 'NL', 'SPACELIST', 'ICON', 'CLASS', 'NODE_DSTART', 'NODE_ID'"
	if types[i] == .NL {
		i += 1
		first = "'SPACELINE', 'SPACELIST', 'ICON', 'CLASS', 'NODE_DSTART', 'NODE_ID'"
	}

	for {
		t := types[i]
		level := 0
		indented := t == .SPACELIST
		if indented {
			level = shared.utf16_len(texts[i])
			i += 1
			t = types[i]
		}
		if t == .NODE_ID || t == .NODE_DSTART {
			id: Maybe(string)
			descr: string
			type := 0
			if t == .NODE_ID {
				id = texts[i]
				i += 1
			}
			if types[i] == .NODE_DSTART {
				start := texts[i]
				i += 1
				if types[i] != .NODE_DESCR {
					return fail(diagram, src, types, starts, i, kanban, "'NODE_DESCR'")
				}
				descr = texts[i]
				i += 1
				if types[i] != .NODE_DEND {
					return fail(diagram, src, types, starts, i, kanban, "'NODE_DEND'")
				}
				end := texts[i]
				i += 1
				if !is_stop(types[i]) && types[i] != .SHAPE_DATA {
					return fail(diagram, src, types, starts, i, kanban, strings.concatenate({STOP, data}))
				}
				type = get(start, end)
			} else {
				if !is_stop(types[i]) && types[i] != .SHAPE_DATA {
					return fail(diagram, src, types, starts, i, kanban, strings.concatenate({STOP, ", 'NODE_DSTART'", data}))
				}
				descr = id.?
			}
			if types[i] == .SHAPE_DATA {
				shape_data := strings.builder_make()
				strings.write_string(&shape_data, texts[i])
				i += 1
				for types[i] == .SHAPE_DATA {
					strings.write_string(&shape_data, texts[i])
					i += 1
				}
				if !is_stop(types[i]) {
					return fail(diagram, src, types, starts, i, kanban, strings.concatenate({STOP, data}))
				}
				db.add_node(db.data, level, id.? or_else descr, descr, type, strings.to_string(shape_data)) or_return
			} else {
				db.add_node(db.data, level, id.? or_else descr, descr, type, nil) or_return
			}
		} else if t == .ICON || t == .CLASS {
			text := texts[i]
			i += 1
			if !is_stop(types[i]) {
				return fail(diagram, src, types, starts, i, kanban, STOP)
			}
			db.decorate_node(db.data, t == .ICON ? Decoration{icon = text} : Decoration{class = text})
		} else if indented {
			if !is_stop(t) {
				return fail(diagram, src, types, starts, i, kanban, strings.concatenate({STOP, ", 'ICON', 'CLASS', 'NODE_DSTART', 'NODE_ID'"}))
			}
		} else if t == .SPACELINE {
			i += 1
			if !is_stop(types[i]) {
				return fail(diagram, src, types, starts, i, kanban, STOP)
			}
		} else {
			return fail(diagram, src, types, starts, i, kanban, first)
		}

		i += 1
		for types[i] == .NL || types[i] == .EOF {
			i += 1
		}
		if types[i] == .END {
			return nil
		}
		if types[i] not_in START {
			return fail(diagram, src, types, starts, i, kanban, strings.concatenate({STOP, ", 'SPACELIST', 'ICON', 'CLASS', 'NODE_DSTART', 'NODE_ID'"}))
		}
	}
}
