// Port of src/diagrams/common/tokens.ts.
package diagram_common

import "base:runtime"
import "core:mem"
import "core:strings"
import "core:sync"
import shared "../../shared"

// Tokenizer for the diagram types Mermaid defines with Langium grammars. Token types are tried
// in order and the first match wins, as in Chevrotain; the tables in each diagram's folder are
// checked against Mermaid's generated lexers by the tests.
//
// The port reads the text by bytes: `starts` and `ends` are byte offsets in `src`, and an error
// turns one into UTF-16 units. A token type's regular expression is a `Matcher`, a procedure
// with the upstream pattern in a comment above it, that reads whole characters where the
// pattern tests a class with characters above ASCII (`\s`, a negated class).

// The end of a match of a regular expression with the sticky flag at byte `at`, or -1 for none.
// `type` is the token type that the matcher belongs to, for a matcher that reads its data
// (`word`, `rest`, `tag`).
Matcher :: proc(src: string, at: int, type: ^Token_Type) -> int

// What a scanner remembers of the text it scans: the variables of the upstream's closure. Each
// token type has one, all zero at the start of each text. A scanner whose variables start at
// other values sets them when `started` is false, and sets `started`.
Scan_State :: struct {
	started: bool,
	values:  [4]int,
}

// `previous` is the last visible token's type index, or -1 at the start.
//
// The upstream's `Scanner` is a closure. The port passes the token type, for its data, and the
// state that a `scanner` keeps for the text (a `match` keeps none, and leaves it as it is).
Scanner :: proc(src: string, at: int, previous: int, type: ^Token_Type, state: ^Scan_State) -> int

Token_Type :: struct {
	name:    string,
	// A literal string (`pattern`), or a regular expression with the sticky flag (`regex`).
	// A type with a `regex`, a `scanner` or a `match` is not a literal.
	pattern: string,
	regex:   Matcher,
	hidden:  bool,
	// Start of a construct that needs a closer. When this matches but the whole pattern does not,
	// no closer exists in the rest of the text, so the pattern is not tried again.
	opener:  Matcher,
	// Every ASCII character a match of a regular expression can start with, when that is known.
	// The type is then tried only at those characters and at characters outside ASCII.
	first:   Maybe(string),
	// Chevrotain's LONGER_ALT. When this type matches, these are tried at the same place, and the
	// first one that matches more text becomes the token. The port names them: each is the
	// first type of the table with that name, where the upstream finds the same object.
	longer:  []string,
	// Makes a matcher that answers as `pattern` does, for a pattern that could rescan the text.
	// It is called once per text, so the matcher may remember what it has scanned. The matcher
	// returns the end of the match, or -1.
	scanner: Scanner,
	// Matches in place of the pattern, for a pattern that would rescan text from every position
	// or that depends on the token before it. Returns the end of the match, or -1.
	match:   Scanner,
	// Data for the procedures above, which the upstream's closures capture: the word of a
	// `keyword`, the name suffix of `title_before`, and a number for a matcher of a type's own.
	word:    string,
	rest:    Matcher,
	tag:     int,
}

Tokens :: struct {
	kinds:  [dynamic]int,
	starts: [dynamic]int,
	ends:   [dynamic]int,
	src:    string,
}

@(private = "file")
Table :: struct {
	// For each ASCII character, the token types that can start with it, in matching order.
	starting: [128][]int,
	every:    []int,
	longer:   [][]int,
	// The table that this was prepared for, to check that a cached one still belongs to it.
	types:    []Token_Type,
}

// The upstream keeps the prepared tables in a WeakMap, by table. The port keeps them for the
// life of the program, by the address of the table, and checks that the table there is still
// the same one. Renders on several threads share them, behind a lock.
@(private = "file")
tables: map[rawptr]^Table
@(private = "file")
tables_lock: sync.RW_Mutex

@(private = "file")
literal :: proc "contextless" (type: Token_Type) -> bool {
	return type.regex == nil && type.scanner == nil && type.match == nil
}

@(private = "file")
prepare :: proc(types: []Token_Type, allocator: mem.Allocator) -> ^Table {
	context.allocator = allocator
	every := make([]int, len(types))
	for k in 0 ..< len(types) {
		every[k] = k
	}
	table := new(Table)
	for c in 0 ..< 128 {
		ch := u8(c)
		list := make([dynamic]int)
		for k in every {
			type := types[k]
			first, has_first := type.first.?
			ok := literal(type) ? len(type.pattern) > 0 && type.pattern[0] == ch : !has_first || strings.index_byte(first, ch) >= 0
			if ok {
				append(&list, k)
			}
		}
		table.starting[c] = list[:]
	}
	table.every = every
	table.longer = make([][]int, len(types))
	for type, k in types {
		if type.longer == nil {
			continue
		}
		alts := make([]int, len(type.longer))
		for name, j in type.longer {
			alts[j] = -1
			for other, i in types {
				if other.name == name {
					alts[j] = i
					break
				}
			}
		}
		table.longer[k] = alts
	}
	table.types = slice_clone(types)
	return table
}

@(private = "file")
slice_clone :: proc(types: []Token_Type) -> []Token_Type {
	out := make([]Token_Type, len(types))
	copy(out, types)
	return out
}

@(private = "file")
same_table :: proc(table: ^Table, types: []Token_Type) -> bool {
	return len(table.types) == len(types) && mem.compare_ptrs(raw_data(table.types), raw_data(types), len(types) * size_of(Token_Type)) == 0
}

// The most tables kept. A table that is made for each text (none of the types does that) is
// prepared again each time, instead of being kept at each address it gets.
@(private = "file")
MAX_TABLES :: 256

@(private = "file")
table_of :: proc(types: []Token_Type) -> ^Table {
	key := raw_data(types)
	full := false
	if sync.shared_guard(&tables_lock) {
		table, ok := tables[key]
		if ok && same_table(table, types) {
			return table
		}
		full = !ok && len(tables) >= MAX_TABLES
	}
	if full {
		return prepare(types, context.allocator)
	}
	table := prepare(types, runtime.heap_allocator())
	if sync.guard(&tables_lock) {
		if tables == nil {
			tables = make(map[rawptr]^Table, runtime.heap_allocator())
		}
		tables[key] = table
	}
	return table
}

tokenize :: proc(src: string, types: []Token_Type, diagram: string) -> (tokens: Tokens, err: ^shared.Error) {
	kinds := make([dynamic]int)
	starts := make([dynamic]int)
	ends := make([dynamic]int)
	dead := make([]bool, len(types))
	table := table_of(types)
	states := make([]Scan_State, len(types))
	n := len(src)

	match :: proc(types: []Token_Type, src: string, k, p: int, kinds: [dynamic]int, dead: []bool, states: []Scan_State) -> int {
		if dead[k] {
			return -1
		}
		type := &types[k]
		previous := len(kinds) > 0 ? kinds[len(kinds) - 1] : -1
		if type.match != nil {
			return type.match(src, p, previous, type, &states[k])
		}
		if type.scanner != nil {
			return type.scanner(src, p, previous, type, &states[k])
		}
		if type.regex == nil {
			return strings.has_prefix(src[p:], type.pattern) ? p + len(type.pattern) : -1
		}
		if end := type.regex(src, p, type); end >= 0 {
			return end
		}
		if type.opener != nil {
			if type.opener(src, p, type) >= 0 {
				dead[k] = true
			}
		}
		return -1
	}

	p := 0
	scan: for p < n {
		c := src[p]
		for k in (c < 128 ? table.starting[c] : table.every) {
			end := match(types, src, k, p, kinds, dead, states)
			if end <= p {
				continue
			}
			kind := k
			if alts := table.longer[k]; alts != nil {
				for alt in alts {
					if alt < 0 {
						continue
					}
					alt_end := match(types, src, alt, p, kinds, dead, states)
					if alt_end > end {
						kind = alt
						end = alt_end
						break
					}
				}
			}
			if !types[kind].hidden {
				append(&kinds, kind)
				append(&starts, p)
				append(&ends, end)
			}
			p = end
			continue scan
		}
		return {}, shared.syntax_error(diagram, src, shared.utf16_index(src, p), "", true)
	}
	append(&kinds, -1)
	append(&starts, n)
	append(&ends, n)
	return {kinds, starts, ends, src}, nil
}

// `[\t ]*` from byte `at`: where the blanks end.
@(private = "file")
blanks :: proc "contextless" (src: string, at: int) -> int {
	at := at
	for at < len(src) && (src[at] == ' ' || src[at] == '\t') {
		at += 1
	}
	return at
}

// `[^\n\r]*?(?=%%)|[^\n\r]*` from byte `at`: the end of the line, or the first `%%` before it.
line_or_comment :: proc "contextless" (src: string, at: int) -> int {
	i := at
	for i < len(src) && src[i] != '\n' && src[i] != '\r' {
		if src[i] == '%' && i + 1 < len(src) && src[i + 1] == '%' {
			return i
		}
		i += 1
	}
	return i
}

// `[^\n\r]*` from byte `at`.
@(private = "file")
line_rest :: proc "contextless" (src: string, at: int) -> int {
	i := at
	for i < len(src) && src[i] != '\n' && src[i] != '\r' {
		i += 1
	}
	return i
}

// `(?:\r?\n|(?!\S))` at byte `at`: where it ends, or -1.
line_break_or_space :: proc(src: string, at: int) -> int {
	if strings.has_prefix(src[at:], "\r\n") {
		return at + 2
	}
	if at < len(src) && src[at] == '\n' {
		return at + 1
	}
	if at >= len(src) || shared.is_space(shared.rune_at(src, at)) {
		return at
	}
	return -1
}

// /[\t ]*accDescr(?:[\t ]*:([^\n\r]*?(?=%%)|[^\n\r]*)|\s*{([^}]*)})/y
@(private = "file")
match_acc_descr :: proc(src: string, at: int, _: ^Token_Type) -> int {
	p := blanks(src, at)
	if !strings.has_prefix(src[p:], "accDescr") {
		return -1
	}
	p += 8
	if q := blanks(src, p); q < len(src) && src[q] == ':' {
		return line_or_comment(src, q + 1)
	}
	q := shared.skip_spaces(src, p)
	if q >= len(src) || src[q] != '{' {
		return -1
	}
	close := strings.index_byte(src[q + 1:], '}')
	return close < 0 ? -1 : q + 1 + close + 1
}

ACC_DESCR :: Token_Type {
	name  = "ACC_DESCR",
	regex = match_acc_descr,
	first = "\t a",
}

// /[\t ]*accTitle[\t ]*:(?:[^\n\r]*?(?=%%)|[^\n\r]*)/y
@(private = "file")
match_acc_title :: proc(src: string, at: int, _: ^Token_Type) -> int {
	p := blanks(src, at)
	if !strings.has_prefix(src[p:], "accTitle") {
		return -1
	}
	p = blanks(src, p + 8)
	if p >= len(src) || src[p] != ':' {
		return -1
	}
	return line_or_comment(src, p + 1)
}

ACC_TITLE :: Token_Type {
	name  = "ACC_TITLE",
	regex = match_acc_title,
	first = "\t a",
}

// /[\t ]*title(?:[\t ][^\n\r]*?(?=%%)|[\t ][^\n\r]*|)/y, and with `rest`:
// [\t ]*title(?:[\t ][^\n\r]*?(?=%%)|[\t ][^\n\r]*|(?!${rest}))
@(private = "file")
match_title :: proc(src: string, at: int, type: ^Token_Type) -> int {
	p := blanks(src, at)
	if !strings.has_prefix(src[p:], "title") {
		return -1
	}
	p += 5
	if p < len(src) && (src[p] == ' ' || src[p] == '\t') {
		return line_or_comment(src, p + 1)
	}
	if type.rest != nil && type.rest(src, p, type) >= 0 {
		return -1
	}
	return p
}

TITLE :: Token_Type {
	name  = "TITLE",
	regex = match_title,
	first = "\t t",
}

// `rest` matches a name suffix so `title` does not split longer names. The port takes the
// matcher of `rest`.
title_before :: proc "contextless" (rest: Matcher) -> Token_Type {
	type := TITLE
	type.rest = rest
	return type
}

// /"([^"\\]|\\.)*"|'([^'\\]|\\.)*'/y
@(private = "file")
match_string :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at >= len(src) || (src[at] != '"' && src[at] != '\'') {
		return -1
	}
	quote := src[at]
	i := at + 1
	for i < len(src) {
		if src[i] == quote {
			return i + 1
		}
		if src[i] != '\\' {
			i += 1
			continue
		}
		// `.`: any character but a line terminator.
		if i + 1 >= len(src) || shared.is_line_end(shared.rune_at(src, i + 1)) {
			return -1
		}
		i += 1 + shared.width_at(src, i + 1)
	}
	return -1
}

STRING :: Token_Type {
	name  = "STRING",
	regex = match_string,
	first = `"'`,
}

// /\r?\n/y
match_newline :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if strings.has_prefix(src[at:], "\r\n") {
		return at + 2
	}
	return at < len(src) && src[at] == '\n' ? at + 1 : -1
}

NEWLINE :: Token_Type {
	name  = "NEWLINE",
	regex = match_newline,
	first = "\r\n",
}

// /[\t ]+/y
@(private = "file")
match_whitespace :: proc(src: string, at: int, _: ^Token_Type) -> int {
	end := blanks(src, at)
	return end > at ? end : -1
}

WHITESPACE :: Token_Type {
	name   = "WHITESPACE",
	regex  = match_whitespace,
	hidden = true,
	first  = "\t ",
}

// /---[\t ]*\r?\n/y
@(private = "file")
match_yaml_opener :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if !strings.has_prefix(src[at:], "---") {
		return -1
	}
	p := blanks(src, at + 3)
	if p < len(src) && src[p] == '\r' {
		p += 1
	}
	return p < len(src) && src[p] == '\n' ? p + 1 : -1
}

// /---[\t ]*\r?\n(?:[\S\s]*?\r?\n)?---(?:\r?\n|(?!\S))/y
//
// The optional group is tried first: the match ends at the first line break that is followed
// by `---` and a line break, a blank or the end. Only when there is none does the closing
// `---` come right after the opening line.
@(private = "file")
match_yaml :: proc(src: string, at: int, type: ^Token_Type) -> int {
	q := match_yaml_opener(src, at, type)
	if q < 0 {
		return -1
	}
	for i := q; i < len(src); {
		next := strings.index_byte(src[i:], '\n')
		if next < 0 {
			break
		}
		p := i + next
		if strings.has_prefix(src[p + 1:], "---") {
			if end := line_break_or_space(src, p + 4); end >= 0 {
				return end
			}
		}
		i = p + 1
	}
	if strings.has_prefix(src[q:], "---") {
		return line_break_or_space(src, q + 3)
	}
	return -1
}

YAML :: Token_Type {
	name   = "YAML",
	regex  = match_yaml,
	hidden = true,
	opener = match_yaml_opener,
	first  = "-",
}

// /[\t ]*%%{/y
@(private = "file")
match_directive_opener :: proc(src: string, at: int, _: ^Token_Type) -> int {
	p := blanks(src, at)
	return strings.has_prefix(src[p:], "%%{") ? p + 3 : -1
}

// /[\t ]*%%{[\S\s]*?}%%(?:\r?\n|(?!\S))/y
@(private = "file")
match_directive :: proc(src: string, at: int, type: ^Token_Type) -> int {
	q := match_directive_opener(src, at, type)
	if q < 0 {
		return -1
	}
	for i := q; i < len(src); {
		next := strings.index(src[i:], "}%%")
		if next < 0 {
			break
		}
		p := i + next
		if end := line_break_or_space(src, p + 3); end >= 0 {
			return end
		}
		i = p + 1
	}
	return -1
}

DIRECTIVE :: Token_Type {
	name   = "DIRECTIVE",
	regex  = match_directive,
	hidden = true,
	opener = match_directive_opener,
	first  = "\t %",
}

// /[\t ]*%%[^\n\r]*/y
@(private = "file")
match_single_line_comment :: proc(src: string, at: int, _: ^Token_Type) -> int {
	p := blanks(src, at)
	return strings.has_prefix(src[p:], "%%") ? line_rest(src, p + 2) : -1
}

SINGLE_LINE_COMMENT :: Token_Type {
	name   = "SINGLE_LINE_COMMENT",
	regex  = match_single_line_comment,
	first  = "\t %",
	hidden = true,
}

// word.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '(?:(?=%%)|(?!\\S))'
@(private = "file")
match_keyword :: proc(src: string, at: int, type: ^Token_Type) -> int {
	if !strings.has_prefix(src[at:], type.word) {
		return -1
	}
	end := at + len(type.word)
	if strings.has_prefix(src[end:], "%%") || end >= len(src) || shared.is_space(shared.rune_at(src, end)) {
		return end
	}
	return -1
}

// Mermaid ends a keyword only at whitespace, a comment, or the end of input.
keyword :: proc "contextless" (word: string) -> Token_Type {
	type := Token_Type{name = word, regex = match_keyword, word = word}
	if word != "" {
		type.first = word[:1]
	}
	return type
}

// The upstream's `{ ...type, name, longer }`: a copy of a type with another name (when `name`
// is not empty) and longer alternatives.
with :: proc "contextless" (type: Token_Type, name := "", longer: []string = nil) -> Token_Type {
	out := type
	if name != "" {
		out.name = name
	}
	if longer != nil {
		out.longer = longer
	}
	return out
}

// const RE_ACC_DESCR = /accDescr(?:[\t ]*:([^\n\r]*)|\s*{([^}]*)})/;
// The first match in `text`: the text of the group that took part.
@(private = "file")
RE_ACC_DESCR :: proc(text: string) -> (inline: string, braced: string, is_inline: bool) {
	from := 0
	for {
		i := strings.index(text[from:], "accDescr")
		if i < 0 {
			return
		}
		p := from + i + 8
		if q := blanks(text, p); q < len(text) && text[q] == ':' {
			return text[q + 1:line_rest(text, q + 1)], "", true
		}
		q := shared.skip_spaces(text, p)
		if q < len(text) && text[q] == '{' {
			if close := strings.index_byte(text[q + 1:], '}'); close >= 0 {
				return "", text[q + 1:q + 1 + close], false
			}
		}
		from += i + 1
	}
}

// const RE_ACC_TITLE = /accTitle[\t ]*:([^\n\r]*)/;
@(private = "file")
RE_ACC_TITLE :: proc(text: string) -> string {
	from := 0
	for {
		i := strings.index(text[from:], "accTitle")
		if i < 0 {
			return ""
		}
		q := blanks(text, from + i + 8)
		if q < len(text) && text[q] == ':' {
			return text[q + 1:line_rest(text, q + 1)]
		}
		from += i + 1
	}
}

// const RE_TITLE = /title([\t ][^\n\r]*|)/;
@(private = "file")
RE_TITLE :: proc(text: string) -> string {
	i := strings.index(text, "title")
	if i < 0 {
		return ""
	}
	p := i + 5
	if p < len(text) && (text[p] == ' ' || text[p] == '\t') {
		return text[p:line_rest(text, p + 1)]
	}
	return ""
}

// /[\t ]{2,}/gm replaced by `with`.
@(private = "file")
collapse_blanks :: proc(text: string) -> string {
	if strings.index(text, "  ") < 0 && strings.index(text, "\t") < 0 {
		return text
	}
	b := strings.builder_make(0, len(text))
	for i := 0; i < len(text); {
		end := blanks(text, i)
		if end - i >= 2 {
			strings.write_byte(&b, ' ')
			i = end
			continue
		}
		strings.write_byte(&b, text[i])
		i += 1
	}
	return strings.to_string(b)
}

@(private = "file")
single :: proc(text: string) -> string {
	return collapse_blanks(shared.js_trim(text))
}

title_value :: proc(text: string) -> string {
	return single(RE_TITLE(text))
}

acc_title_value :: proc(text: string) -> string {
	return single(RE_ACC_TITLE(text))
}

// A line terminator ends at byte `at`: `^` with the `m` flag holds at `at`.
@(private = "file")
line_start :: proc "contextless" (text: string, at: int) -> bool {
	return at == 0 || shared.is_line_end(shared.rune_before(text, at))
}

// .replace(/^\s*/gm, '')
@(private = "file")
trim_line_starts :: proc(text: string) -> string {
	b := strings.builder_make(0, len(text))
	kept := 0
	for at := 0; at <= len(text); {
		if !line_start(text, at) {
			at += max(1, shared.width_at(text, at))
			continue
		}
		end := shared.skip_spaces(text, at)
		strings.write_string(&b, text[kept:at])
		kept = end
		at = end == at ? at + max(1, shared.width_at(text, at)) : end
	}
	strings.write_string(&b, text[kept:])
	return strings.to_string(b)
}

// .replace(/\s+$/gm, ''). In a run of blanks, `$` holds before each line terminator in it and
// at the end of the text: the match runs from the start of the run to the last of those.
@(private = "file")
trim_line_ends :: proc(text: string) -> string {
	b := strings.builder_make(0, len(text))
	kept := 0
	for at := 0; at < len(text); {
		r, w := shared.decode_at(text, at)
		if !shared.is_space(r) {
			at += w
			continue
		}
		last := -1
		end := at
		for end < len(text) {
			c, cw := shared.decode_at(text, end)
			if !shared.is_space(c) {
				break
			}
			if end > at && shared.is_line_end(c) {
				last = end
			}
			end += cw
		}
		if end == len(text) {
			last = end
		}
		if last > at {
			strings.write_string(&b, text[kept:at])
			kept = last
		}
		at = end
	}
	strings.write_string(&b, text[kept:])
	return strings.to_string(b)
}

// .replace(/[\n\r]{2,}/gm, '\n')
@(private = "file")
collapse_breaks :: proc(text: string) -> string {
	b := strings.builder_make(0, len(text))
	for i := 0; i < len(text); {
		end := i
		for end < len(text) && (text[end] == '\n' || text[end] == '\r') {
			end += 1
		}
		if end - i >= 2 {
			strings.write_byte(&b, '\n')
			i = end
			continue
		}
		strings.write_byte(&b, text[i])
		i += 1
	}
	return strings.to_string(b)
}

acc_descr_value :: proc(text: string) -> string {
	inline, braced, is_inline := RE_ACC_DESCR(text)
	if is_inline {
		return single(inline)
	}
	return collapse_breaks(collapse_blanks(trim_line_ends(trim_line_starts(braced))))
}

@(private = "file")
ESCAPES :: [128]u8 {
	'b' = '\b',
	'f' = '\f',
	'n' = '\n',
	'r' = '\r',
	't' = '\t',
	'v' = '\v',
	'0' = 0,
}

// `text` is a STRING token: a quote at each end.
string_value :: proc(text: string) -> string {
	if strings.index_byte(text, '\\') < 0 {
		return text[1:len(text) - 1]
	}
	escapes := ESCAPES
	b := strings.builder_make(0, len(text))
	for i := 1; i < len(text) - 1; {
		c := text[i]
		if c == '\\' {
			i += 1
			next := text[i]
			if next < 128 && (escapes[next] != 0 || next == '0') {
				strings.write_byte(&b, escapes[next])
				i += 1
			} else {
				w := shared.width_at(text, i)
				strings.write_string(&b, text[i:i + w])
				i += w
			}
		} else {
			strings.write_byte(&b, c)
			i += 1
		}
	}
	return strings.to_string(b)
}

// Reads tokens for a hand-written parser, with Chevrotain-style messages on failure. The
// methods of the upstream's class are the procedures `reader_…`.
Reader :: struct {
	i:       int,
	kinds:   []int,
	tokens:  Tokens,
	types:   []Token_Type,
	diagram: string,
}

reader_make :: proc(tokens: Tokens, types: []Token_Type, diagram: string) -> Reader {
	return {i = 0, kinds = tokens.kinds[:], tokens = tokens, types = types, diagram = diagram}
}

// `get kind`.
reader_kind :: proc "contextless" (r: ^Reader) -> int {
	return r.kinds[r.i]
}

// `text(index = this.i)`: the port's default, -1, is `this.i`.
reader_text :: proc "contextless" (r: ^Reader, index := -1) -> string {
	index := index < 0 ? r.i : index
	return r.tokens.src[r.tokens.starts[index]:r.tokens.ends[index]]
}

reader_take :: proc "contextless" (r: ^Reader) -> string {
	r.i += 1
	return reader_text(r, r.i - 1)
}

reader_accept :: proc "contextless" (r: ^Reader, kind: int) -> bool {
	if r.kinds[r.i] != kind {
		return false
	}
	r.i += 1
	return true
}

reader_expect :: proc(r: ^Reader, kind: int) -> (string, ^shared.Error) {
	if r.kinds[r.i] != kind {
		return "", reader_fail(r, strings.concatenate({"token of type '", r.types[kind].name, "'"}))
	}
	return reader_take(r), nil
}

// The upstream throws; the port returns the error, for the caller to return.
reader_fail :: proc(r: ^Reader, expected: string) -> ^shared.Error {
	found := reader_kind(r) == -1 ? "end of input" : strings.concatenate({"`", reader_text(r), "`"})
	src := r.tokens.src
	starts := r.tokens.starts
	ends := r.tokens.ends
	at := starts[r.i]
	if reader_kind(r) == -1 {
		// Locate EOF errors after the last token, before trailing line breaks and hidden comments.
		k := r.i
		for k > 0 && shared.js_trim(src[starts[k - 1]:ends[k - 1]]) == "" {
			k -= 1
		}
		if k > 0 {
			at = ends[k - 1]
		}
	}
	return shared.syntax_error(
		r.diagram,
		src,
		shared.utf16_index(src, at),
		strings.concatenate({"Expecting ", expected, " but found ", found, "."}),
	)
}

// /0|[1-9][0-9]*(?!\.)/y: the first alternative takes a `0` whatever follows it; the second
// backtracks, so digits before a point give up their last digit (`12.` matches `1`, and `1.`
// does not match).
match_int :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at >= len(src) {
		return -1
	}
	if src[at] == '0' {
		return at + 1
	}
	if src[at] < '1' || src[at] > '9' {
		return -1
	}
	end := shared.digits_end(src, at + 1)
	if end < len(src) && src[end] == '.' {
		end -= 1
	}
	return end > at ? end : -1
}

// /[\w]([-\w]*\w)?/y: a word character, then the longest run of word characters and hyphens
// that ends with a word character.
match_id :: proc(src: string, at: int, _: ^Token_Type) -> int {
	if at >= len(src) || !shared.is_word(rune(src[at])) {
		return -1
	}
	end := at + 1
	for p := at + 1; p < len(src) && (shared.is_word(rune(src[p])) || src[p] == '-'); p += 1 {
		if src[p] != '-' {
			end = p + 1
		}
	}
	return end
}

// The end of a statement of a Langium grammar: the end of the input, or one or more tokens of
// the kind `newline`; else the error that the upstream's parser throws.
end_of_line :: proc(r: ^Reader, newline: int) -> ^shared.Error {
	if reader_kind(r) == -1 {
		return nil
	}
	if reader_kind(r) != newline {
		return reader_fail(r, "a line break or the end of input")
	}
	for reader_kind(r) == newline {
		r.i += 1
	}
	return nil
}
