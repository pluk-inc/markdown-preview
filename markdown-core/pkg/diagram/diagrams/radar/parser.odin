// Port of src/diagrams/radar/parser.ts.
package diagram_radar

import "core:strings"
import shared "../../shared"
import common "../common"

// The upstream's `const enum T`: the index of each type in `RADAR_TOKENS`.
@(private = "file")
T_RADAR_COLON :: 0
@(private = "file")
T_RADAR :: 1
@(private = "file")
T_SHOW_LEGEND :: 2
@(private = "file")
T_GRATICULE :: 3
@(private = "file")
T_CURVE :: 4
@(private = "file")
T_TICKS :: 5
@(private = "file")
T_AXIS :: 6
@(private = "file")
T_MAX :: 7
@(private = "file")
T_MIN :: 8
@(private = "file")
T_COLON :: 9
@(private = "file")
T_COMMA :: 10
@(private = "file")
T_OPEN :: 11
@(private = "file")
T_CLOSE :: 12
@(private = "file")
T_OPEN_BRACE :: 13
@(private = "file")
T_CLOSE_BRACE :: 14
@(private = "file")
T_GRATICULE_VALUE :: 15
@(private = "file")
T_BOOLEAN :: 16
@(private = "file")
T_ACC_DESCR :: 17
@(private = "file")
T_ACC_TITLE :: 18
@(private = "file")
T_TITLE :: 19
@(private = "file")
T_NUMBER :: 20
@(private = "file")
T_STRING :: 21
@(private = "file")
T_ID :: 22
@(private = "file")
T_NEWLINE :: 23

// The upstream's module variables, for the text that is being lexed: one set for each thread.
@(private = "file", thread_local)
run_from: int
@(private = "file", thread_local)
run_end: int

// The NUMBER pattern without its backtracking. As a regular expression it reads to the end of a
// run of digits from every position in the run, which is quadratic for a long run of zeros.
//
// /(?:[0-9]+\.[0-9]+(?!\.))|(?:0|[1-9][0-9]*(?!\.))/y
@(private = "file")
match_number :: proc(src: string, at: int, _previous: int, _type: ^common.Token_Type, _state: ^common.Scan_State) -> int {
	if at < run_from || at >= run_end {
		run_from = at
		run_end = shared.digits_end(src, at)
	}
	whole := run_end
	if whole == at {
		return -1
	}
	dot := whole < len(src) && src[whole] == '.'
	if dot {
		fraction := shared.digits_end(src, whole + 1)
		length := fraction - whole - 1
		if length > 0 && !(fraction < len(src) && src[fraction] == '.') {
			return fraction
		}
		if length > 1 {
			return fraction - 1
		}
	}
	if src[at] == '0' {
		return at + 1
	}
	if !dot {
		return whole
	}
	return whole - 1 > at ? whole - 1 : -1
}

// const RE_BLOCK = /[\t ]*accDescr\s*{/y: the end of the match at `at`, or -1.
@(private = "file")
RE_BLOCK :: proc(src: string, at: int) -> int {
	p := at
	for p < len(src) && (src[p] == '\t' || src[p] == ' ') {
		p += 1
	}
	if !strings.has_prefix(src[p:], "accDescr") {
		return -1
	}
	p = shared.skip_spaces(src, p + 8)
	return p < len(src) && src[p] == '{' ? p + 1 : -1
}

@(private = "file", thread_local)
last_brace: int

// In the other grammars an `accDescr {` that never closes ends the lexing. Here `accDescr` is
// also a name and `{` a token, so each unclosed one would read to the end of the text again.
//
// The upstream's `RE_ACC_DESCR` is the pattern of `ACC_DESCR`: its matcher here.
@(private = "file")
match_acc_descr :: proc(src: string, at: int, _previous: int, type: ^common.Token_Type, _state: ^common.Scan_State) -> int {
	if end := RE_BLOCK(src, at); end >= 0 {
		if last_brace == -2 {
			last_brace = strings.last_index_byte(src, '}')
		}
		if end > last_brace {
			return -1
		}
	}
	return common.ACC_DESCR.regex(src, at, type)
}

@(private = "file")
ID :: common.Token_Type {
	name  = "ID",
	regex = common.match_id,
}

// const RE_NAME_REST = /[-\w]*\w/y
@(private = "file")
RE_NAME_REST :: proc(src: string, at: int, _: ^common.Token_Type) -> int {
	end := -1
	for p := at; p < len(src) && (shared.is_word(rune(src[p])) || src[p] == '-'); p += 1 {
		if src[p] != '-' {
			end = p + 1
		}
	}
	return end
}

// The upstream's `optionValue(pattern, option)`: gives way to a longer name, except right after
// its option, as in `graticule polygonaxis`. The port passes the end of the pattern's match.
@(private = "file")
option_value :: proc(src: string, end: int, previous: int, option: int) -> int {
	if end < 0 {
		return -1
	}
	if previous == option {
		return end
	}
	return RE_NAME_REST(src, end, nil) >= 0 ? -1 : end
}

// optionValue(/circle|polygon/y, T.graticule)
@(private = "file")
match_graticule :: proc(src: string, at: int, previous: int, _type: ^common.Token_Type, _state: ^common.Scan_State) -> int {
	end := -1
	if strings.has_prefix(src[at:], "circle") {
		end = at + 6
	} else if strings.has_prefix(src[at:], "polygon") {
		end = at + 7
	}
	return option_value(src, end, previous, T_GRATICULE)
}

// optionValue(/true|false/y, T.showLegend)
@(private = "file")
match_boolean :: proc(src: string, at: int, previous: int, _type: ^common.Token_Type, _state: ^common.Scan_State) -> int {
	end := -1
	if strings.has_prefix(src[at:], "true") {
		end = at + 4
	} else if strings.has_prefix(src[at:], "false") {
		end = at + 5
	}
	return option_value(src, end, previous, T_SHOW_LEGEND)
}

@(private = "file")
LONGER_ID := []string{"ID"}

@(private = "file")
word :: proc "contextless" (text: string) -> common.Token_Type {
	return {name = text, pattern = text, longer = LONGER_ID}
}

@(private = "file")
mark :: proc "contextless" (text: string) -> common.Token_Type {
	return {name = text, pattern = text}
}

// `{ ...type, match }`.
@(private = "file")
with_match :: proc "contextless" (type: common.Token_Type, match: common.Scanner) -> common.Token_Type {
	out := type
	out.match = match
	return out
}

RADAR_TOKENS := [?]common.Token_Type {
	mark("radar-beta:"),
	common.with(common.keyword("radar-beta"), longer = LONGER_ID),
	word("showLegend"),
	word("graticule"),
	word("curve"),
	word("ticks"),
	word("axis"),
	word("max"),
	word("min"),
	mark(":"),
	mark(","),
	mark("["),
	mark("]"),
	mark("{"),
	mark("}"),
	{name = "GRATICULE", match = match_graticule},
	{name = "BOOLEAN", match = match_boolean},
	with_match(common.ACC_DESCR, match_acc_descr),
	common.ACC_TITLE,
	// titleBefore(String.raw`[-\w]*\w`)
	common.title_before(RE_NAME_REST),
	{name = "NUMBER", match = match_number},
	common.STRING,
	ID,
	common.NEWLINE,
	common.WHITESPACE,
	common.YAML,
	common.DIRECTIVE,
	common.SINGLE_LINE_COMMENT,
}

Axis_Ast :: struct {
	name:  string,
	label: Maybe(string),
}

// Langium leaves the reference unresolved; Mermaid reads only its text (`axis`).
Entry_Ast :: struct {
	axis:  Maybe(string),
	value: f64,
}

Curve_Ast :: struct {
	name:    string,
	label:   Maybe(string),
	entries: [dynamic]Entry_Ast,
}

Option_Value :: union {
	bool,
	f64,
	string,
}

// `name` is "showLegend", "ticks", "max", "min" or "graticule".
Option_Ast :: struct {
	name:  string,
	value: Option_Value,
}

Radar_Ast :: struct {
	title:     Maybe(string),
	acc_title: Maybe(string),
	acc_descr: Maybe(string),
	axes:      [dynamic]Axis_Ast,
	curves:    [dynamic]Curve_Ast,
	options:   [dynamic]Option_Ast,
}

lex_radar :: proc(src: string) -> (common.Tokens, ^shared.Error) {
	run_from = 0
	run_end = 0
	last_brace = -2
	return common.tokenize(src, RADAR_TOKENS[:], "radar")
}

// The upstream's closures inside `parseRadar` are the procedures below, which take the reader.

@(private = "file")
newlines :: proc(r: ^common.Reader) {
	for common.reader_kind(r) == T_NEWLINE {
		r.i += 1
	}
}

@(private = "file")
label :: proc(r: ^common.Reader) -> (text: Maybe(string), err: ^shared.Error) {
	if !common.reader_accept(r, T_OPEN) {
		return nil, nil
	}
	text = common.string_value(common.reader_expect(r, T_STRING) or_return)
	common.reader_expect(r, T_CLOSE) or_return
	return text, nil
}

@(private = "file")
entry :: proc(r: ^common.Reader, detailed: bool) -> (out: Entry_Ast, err: ^shared.Error) {
	if !detailed {
		return {value = shared.js_string_to_number(common.reader_expect(r, T_NUMBER) or_return)}, nil
	}
	axis := common.reader_expect(r, T_ID) or_return
	common.reader_accept(r, T_COLON)
	return {axis = axis, value = shared.js_string_to_number(common.reader_expect(r, T_NUMBER) or_return)}, nil
}

@(private = "file")
curve :: proc(r: ^common.Reader) -> (node: Curve_Ast, err: ^shared.Error) {
	node.name = common.reader_expect(r, T_ID) or_return
	node.label = label(r) or_return
	common.reader_expect(r, T_OPEN_BRACE) or_return
	newlines(r)
	if common.reader_kind(r) != T_NUMBER && common.reader_kind(r) != T_ID {
		return {}, common.reader_fail(r, "a number or an axis name")
	}
	detailed := common.reader_kind(r) == T_ID
	append(&node.entries, entry(r, detailed) or_return)
	for common.reader_accept(r, T_COMMA) {
		newlines(r)
		append(&node.entries, entry(r, detailed) or_return)
	}
	newlines(r)
	common.reader_expect(r, T_CLOSE_BRACE) or_return
	return node, nil
}

@(private = "file")
axis :: proc(r: ^common.Reader) -> (node: Axis_Ast, err: ^shared.Error) {
	node.name = common.reader_expect(r, T_ID) or_return
	node.label = label(r) or_return
	return node, nil
}

@(private = "file")
option :: proc(r: ^common.Reader) -> (node: Option_Ast, err: ^shared.Error) {
	kind := common.reader_kind(r)
	node.name = common.reader_take(r)
	if kind == T_SHOW_LEGEND {
		node.value = (common.reader_expect(r, T_BOOLEAN) or_return) == "true"
	} else if kind == T_GRATICULE {
		node.value = common.reader_expect(r, T_GRATICULE_VALUE) or_return
	} else {
		node.value = shared.js_string_to_number(common.reader_expect(r, T_NUMBER) or_return)
	}
	return node, nil
}

@(private = "file")
is_option :: proc(r: ^common.Reader) -> bool {
	kind := common.reader_kind(r)
	return kind == T_SHOW_LEGEND || kind == T_TICKS || kind == T_MAX || kind == T_MIN || kind == T_GRATICULE
}

parse_radar :: proc(src: string) -> (ast: Radar_Ast, err: ^shared.Error) {
	r := common.reader_make(lex_radar(src) or_return, RADAR_TOKENS[:], "radar")

	newlines(&r)
	if !common.reader_accept(&r, T_RADAR_COLON) {
		common.reader_expect(&r, T_RADAR) or_return
		common.reader_accept(&r, T_COLON)
	}
	newlines(&r)
	for common.reader_kind(&r) != -1 {
		switch common.reader_kind(&r) {
		case T_NEWLINE:
			r.i += 1
		case T_ACC_DESCR:
			ast.acc_descr = common.acc_descr_value(common.reader_take(&r))
			common.end_of_line(&r, T_NEWLINE) or_return
		case T_ACC_TITLE:
			ast.acc_title = common.acc_title_value(common.reader_take(&r))
			common.end_of_line(&r, T_NEWLINE) or_return
		case T_TITLE:
			ast.title = common.title_value(common.reader_take(&r))
			common.end_of_line(&r, T_NEWLINE) or_return
		case T_AXIS:
			r.i += 1
			for {
				append(&ast.axes, axis(&r) or_return)
				if !common.reader_accept(&r, T_COMMA) {
					break
				}
			}
		case T_CURVE:
			r.i += 1
			for {
				append(&ast.curves, curve(&r) or_return)
				if !common.reader_accept(&r, T_COMMA) {
					break
				}
			}
		case:
			if !is_option(&r) {
				return {}, common.reader_fail(&r, "an axis, a curve, an option, a title, or a line break")
			}
			append(&ast.options, option(&r) or_return)
			for common.reader_accept(&r, T_COMMA) {
				if !is_option(&r) {
					return {}, common.reader_fail(&r, "an option")
				}
				append(&ast.options, option(&r) or_return)
			}
		}
	}
	return ast, nil
}
