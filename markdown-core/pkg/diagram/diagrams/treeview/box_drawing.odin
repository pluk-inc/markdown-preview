// Port of src/diagrams/treeview/boxDrawing.ts.
package diagram_treeview

import "core:strings"
import shared "../../shared"

// Mermaid's box-drawing preprocessor: turns `├──`, `└──`, `│` (and the heavy variants) into the
// indentation the grammar reads.

// const ALL_BOX_CHARS = /[─━│┃└┗├┣]/;
@(private = "file")
is_box_char :: proc "contextless" (c: rune) -> bool {
	switch c {
	case '─', '━', '│', '┃', '└', '┗', '├', '┣':
		return true
	}
	return false
}

// const BRANCH_CHAR = /[└┗├┣]/;
@(private = "file")
is_branch_char :: proc "contextless" (c: rune) -> bool {
	return c == '└' || c == '┗' || c == '├' || c == '┣'
}

// const DASH_CHAR = /[─━]/;
@(private = "file")
is_dash_char :: proc "contextless" (c: rune) -> bool {
	return c == '─' || c == '━'
}

// `ALL_BOX_CHARS.test(text)`.
@(private = "file")
has_box_char :: proc(text: string) -> bool {
	for c in text {
		if is_box_char(c) {
			return true
		}
	}
	return false
}

// const DECORATION_ONLY = /^[\s│┃]+$/;
@(private = "file")
decoration_only :: proc(line: string) -> bool {
	if line == "" {
		return false
	}
	for c in line {
		if !shared.is_space(c) && c != '│' && c != '┃' {
			return false
		}
	}
	return true
}

// const BOX_ONLY = /^[\s─━│┃└┗├┣]+$/;
@(private = "file")
box_only :: proc(line: string) -> bool {
	if line == "" {
		return false
	}
	for c in line {
		if !shared.is_space(c) && !is_box_char(c) {
			return false
		}
	}
	return true
}

// const METADATA_LINE = /^\s*(title[\t ]|accTitle[\t ]*:|accDescr[\t ]*[:{])/;
@(private = "file")
metadata_line :: proc(line: string) -> bool {
	p := shared.skip_spaces(line, 0)
	rest := line[p:]
	blanks :: proc(s: string, at: int) -> int {
		at := at
		for at < len(s) && (s[at] == ' ' || s[at] == '\t') {
			at += 1
		}
		return at
	}
	if strings.has_prefix(rest, "title") {
		return len(rest) > 5 && (rest[5] == ' ' || rest[5] == '\t')
	}
	if strings.has_prefix(rest, "accTitle") {
		q := blanks(rest, 8)
		return q < len(rest) && rest[q] == ':'
	}
	if strings.has_prefix(rest, "accDescr") {
		q := blanks(rest, 8)
		return q < len(rest) && (rest[q] == ':' || rest[q] == '{')
	}
	return false
}

// const COMMENT_LINE = /^\s*%%/;
@(private = "file")
comment_line :: proc(line: string) -> bool {
	return strings.has_prefix(line[shared.skip_spaces(line, 0):], "%%")
}

@(private = "file")
INDENT_UNIT :: "    "

// Where a rewritten line came from: `(at) => beforeTabs(line, pos + Math.max(at - indent, 0))`.
Column_Map :: struct {
	line:   string,
	pos:    int,
	indent: int,
}

Preprocess_Result :: struct {
	text:     string,
	// Output line number to original line number, both from 1: `line_map[n - 1]`. Empty when
	// the text is unchanged.
	line_map: [dynamic]int,
	// Per output line, maps rewritten indices to original indices.
	columns:  map[int]Column_Map,
}

is_box_drawing_format :: proc(lines: []string) -> bool {
	for line in lines {
		if has_box_char(line) {
			return true
		}
	}
	return false
}

// The index of the first branch character of a line, in UTF-16 units, or -1.
@(private = "file")
branch_index :: proc(line: string) -> (units: int, at: int) {
	units = 0
	for i := 0; i < len(line); {
		c, w := shared.decode_at(line, i)
		if is_branch_char(c) {
			return units, i
		}
		units += w == 4 ? 2 : 1
		i += w
	}
	return -1, -1
}

@(private = "file")
infer_segment_width :: proc(content_lines: []string) -> int {
	for line in content_lines {
		index, _ := branch_index(line)
		if index > 0 {
			return index
		}
	}
	return 4
}

// message.replace(/\bline\s+(\d+)\b/gi, …): a line number in `line_map` becomes the original one.
remap_error_lines :: proc(message: string, from_line: int, to_line: int) -> string {
	word :: proc "contextless" (c: u8) -> bool {
		return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_'
	}
	b := strings.builder_make(0, len(message))
	i := 0
	for i < len(message) {
		if i + 4 <= len(message) && (i == 0 || !word(message[i - 1])) && shared.ascii_lower(message[i:i + 4]) == "line" {
			p := i + 4
			q := shared.skip_spaces(message, p)
			d := q
			for d < len(message) && message[d] >= '0' && message[d] <= '9' {
				d += 1
			}
			if q > p && d > q && (d == len(message) || !word(message[d])) {
				n := 0
				for k in q ..< d {
					n = n * 10 + int(message[k] - '0')
					if n > 1 << 53 {
						n = 1 << 53
					}
				}
				if n == from_line && to_line != 0 {
					strings.write_string(&b, "line ")
					strings.write_string(&b, shared.js_int(to_line))
				} else {
					strings.write_string(&b, message[i:d])
				}
				i = d
				continue
			}
		}
		strings.write_byte(&b, message[i])
		i += 1
	}
	return strings.to_string(b)
}

// The offset where a line (from 1) starts, in UTF-16 units.
line_start :: proc(text: string, line: int) -> int {
	at := 0
	for n := 1; n < line; n += 1 {
		next := strings.index_byte(text[at:], '\n')
		at = next == -1 ? 0 : at + next + 1
	}
	return shared.utf16_index(text, at)
}

@(private = "file")
fail :: proc(input: string, index: int, message: string) -> ^shared.Error {
	loc := shared.locate(input, line_start(input, index + 1))
	return shared.new_error(
		strings.concatenate({"Line ", shared.js_int(loc.line), ": ", message}),
		.Syntax,
		{type = "treeView", line = loc.line},
	)
}

// Undo four-space tab expansion. Indices are UTF-16 units.
before_tabs :: proc(line: string, at: int) -> int {
	units := shared.utf16_units(line)
	i := 0
	for n := 0; i < len(units) && n < at; i += 1 {
		n += units[i] == '\t' ? 4 : 1
	}
	return i
}

preprocess_box_drawing :: proc(input: string) -> (result: Preprocess_Result, err: ^shared.Error) {
	result.text = input
	if !has_box_char(input) {
		return
	}
	lines := strings.split(input, "\n")

	keyword_idx := -1
	for line, i in lines {
		if shared.js_trim(line) == "treeView-beta" {
			keyword_idx = i
			break
		}
	}
	if keyword_idx == -1 {
		return
	}

	passes :: proc(line: string) -> bool {
		return shared.js_trim(line) == "" || comment_line(line) || metadata_line(line)
	}

	content_lines := make([dynamic]string)
	for i := keyword_idx + 1; i < len(lines); i += 1 {
		line := lines[i]
		if passes(line) || decoration_only(line) {
			continue
		}
		append(&content_lines, expand_tabs(line))
	}
	if !is_box_drawing_format(content_lines[:]) {
		return
	}

	segment_width := infer_segment_width(content_lines[:])
	out := make([dynamic]string)
	line_map := make([dynamic]int)
	columns := make(map[int]Column_Map)

	for i in 0 ..= keyword_idx {
		append(&out, lines[i])
		append(&line_map, i + 1)
	}
	for i := keyword_idx + 1; i < len(lines); i += 1 {
		line := lines[i]
		if passes(line) {
			append(&out, line)
			append(&line_map, i + 1)
			continue
		}
		if decoration_only(line) {
			continue
		}

		normalized := expand_tabs(line)
		index, at := branch_index(normalized)
		if index >= 0 {
			depth := int(shared.js_round(f64(index) / f64(segment_width))) + 1
			pos := index + 1
			bpos := at + shared.width_at(normalized, at)
			for bpos < len(normalized) && is_dash_char(shared.rune_at(normalized, bpos)) {
				pos += 1
				bpos += shared.width_at(normalized, bpos)
			}
			for bpos < len(normalized) && normalized[bpos] == ' ' {
				pos += 1
				bpos += 1
			}
			content := shared.js_trim_end(normalized[bpos:])
			if content == "" {
				return {}, fail(input, i, "Empty node — expected a filename or directory name after the box-drawing prefix")
			}
			indent := strings.repeat(INDENT_UNIT, depth)
			append(&out, strings.concatenate({indent, content}))
			append(&line_map, i + 1)
			columns[len(out)] = {line = line, pos = pos, indent = len(indent)}
		} else if box_only(normalized) {
			continue
		} else if has_box_char(normalized) {
			// A name that happens to contain a box character, such as "Section ─ A.txt", is a root item.
			append(&out, line)
			append(&line_map, i + 1)
		} else if normalized != "" && shared.is_space(shared.rune_at(normalized, 0)) {
			return {}, fail(
				input,
				i,
				"Unexpected indentation without box-drawing characters. In box-drawing format, use ├── or └── prefixes for indented nodes.",
			)
		} else {
			append(&out, line)
			append(&line_map, i + 1)
		}
	}
	return {text = strings.join(out[:], "\n"), line_map = line_map, columns = columns}, nil
}

// `line.replace(/\t/g, '    ')`.
@(private = "file")
expand_tabs :: proc(line: string) -> string {
	if strings.index_byte(line, '\t') == -1 {
		return line
	}
	out, _ := strings.replace_all(line, "\t", "    ")
	return out
}
