// Port of src/diagrams/c4/lexer.ts.
package diagram_c4

import "core:strings"
import shared "../../shared"

// Token text is src[starts[i]:ends[i]]; nothing is copied until the parser asks for it.
//
// The upstream reads the text by UTF-16 units; the port reads it by bytes, and reads a whole
// character where the upstream tests a unit with `isSpace` (every space is one unit). Each
// delimiter is ASCII, so the two split the text in the same places. Offsets are bytes.
Tokens :: struct {
	types:  [dynamic]T,
	starts: [dynamic]int,
	ends:   [dynamic]int,
}

@(private = "file")
S :: enum u8 {
	INITIAL,
	struct_,
	attribute,
	string_,
	string_kv,
	string_kv_key,
	string_kv_value,
	acc,
	acc_descr_multiline,
}

@(private = "file")
keyword :: proc(word: string) -> (T, bool) {
	switch word {
	case "C4Context":
		return .C4_CONTEXT, true
	case "C4Container":
		return .C4_CONTAINER, true
	case "C4Component":
		return .C4_COMPONENT, true
	case "C4Dynamic":
		return .C4_DYNAMIC, true
	case "C4Deployment":
		return .C4_DEPLOYMENT, true
	case "Person":
		return .PERSON, true
	case "Person_Ext":
		return .PERSON_EXT, true
	case "System":
		return .SYSTEM, true
	case "SystemDb":
		return .SYSTEM_DB, true
	case "SystemQueue":
		return .SYSTEM_QUEUE, true
	case "System_Ext":
		return .SYSTEM_EXT, true
	case "SystemDb_Ext":
		return .SYSTEM_EXT_DB, true
	case "SystemQueue_Ext":
		return .SYSTEM_EXT_QUEUE, true
	case "Container":
		return .CONTAINER, true
	case "ContainerDb":
		return .CONTAINER_DB, true
	case "ContainerQueue":
		return .CONTAINER_QUEUE, true
	case "Container_Ext":
		return .CONTAINER_EXT, true
	case "ContainerDb_Ext":
		return .CONTAINER_EXT_DB, true
	case "ContainerQueue_Ext":
		return .CONTAINER_EXT_QUEUE, true
	case "Component":
		return .COMPONENT, true
	case "ComponentDb":
		return .COMPONENT_DB, true
	case "ComponentQueue":
		return .COMPONENT_QUEUE, true
	case "Component_Ext":
		return .COMPONENT_EXT, true
	case "ComponentDb_Ext":
		return .COMPONENT_EXT_DB, true
	case "ComponentQueue_Ext":
		return .COMPONENT_EXT_QUEUE, true
	case "Enterprise_Boundary":
		return .ENTERPRISE_BOUNDARY, true
	case "System_Boundary":
		return .SYSTEM_BOUNDARY, true
	case "Boundary":
		return .BOUNDARY, true
	case "Container_Boundary":
		return .CONTAINER_BOUNDARY, true
	case "Deployment_Node":
		return .NODE, true
	case "Node":
		return .NODE, true
	case "Node_L":
		return .NODE_L, true
	case "Node_R":
		return .NODE_R, true
	case "Rel":
		return .REL, true
	case "BiRel":
		return .BIREL, true
	case "Rel_Up":
		return .REL_U, true
	case "Rel_U":
		return .REL_U, true
	case "Rel_Down":
		return .REL_D, true
	case "Rel_D":
		return .REL_D, true
	case "Rel_Left":
		return .REL_L, true
	case "Rel_L":
		return .REL_L, true
	case "Rel_Right":
		return .REL_R, true
	case "Rel_R":
		return .REL_R, true
	case "Rel_Back":
		return .REL_B, true
	case "RelIndex":
		return .REL_INDEX, true
	case "UpdateElementStyle":
		return .UPDATE_EL_STYLE, true
	case "UpdateRelStyle":
		return .UPDATE_REL_STYLE, true
	case "UpdateLayoutConfig":
		return .UPDATE_LAYOUT_CONFIG, true
	}
	return .END, false
}

@(private = "file")
DIRECTIONS := [4]string{"TB", "BT", "RL", "LR"}

// const RE_DIRECTION = [
//   /.*direction\s+TB[^\n]*/y,
//   /.*direction\s+BT[^\n]*/y,
//   /.*direction\s+RL[^\n]*/y,
//   /.*direction\s+LR[^\n]*/y,
// ];
// The end of the match at `p`, or -1. `.*` stops at the line end and gives back from there, so the
// match starts at the last `direction` of the line that the rest matches after.
@(private = "file")
direction_end :: proc(src: string, p: int, line_end: int, word: string) -> int {
	for d := line_end - 1; d >= p; d -= 1 {
		if !strings.has_prefix(src[d:], "direction") {
			continue
		}
		q := d + 9
		spaces := shared.skip_spaces(src, q)
		if spaces == q || !strings.has_prefix(src[spaces:], word) {
			continue
		}
		q = spaces + len(word)
		nl := strings.index_byte(src[q:], '\n')
		return nl == -1 ? len(src) : q + nl
	}
	return -1
}

// const RE_LINE_END = /[\n\r  ]/g;
// The first line end at or after `p`, or the end of the text.
@(private = "file")
line_end_at :: proc(src: string, p: int) -> int {
	for q := p; q < len(src); q += 1 {
		c := src[q]
		if c == '\n' || c == '\r' {
			return q
		}
		// U+2028 and U+2029: E2 80 A8 and E2 80 A9.
		if c == 0xe2 && q + 2 < len(src) && src[q + 1] == 0x80 && (src[q + 2] == 0xa8 || src[q + 2] == 0xa9) {
			return q
		}
	}
	return len(src)
}

// Consume line breaks too: the grammar rejects blank statements.
// const RE_BARE_TITLE = /title[^\S\r\n]*(?=[\r\n]|$)\s*/y;
// The end of the match at `p`, or -1.
@(private = "file")
bare_title_end :: proc(src: string, p: int) -> int {
	if !strings.has_prefix(src[p:], "title") {
		return -1
	}
	q := p + 5
	for q < len(src) {
		c := shared.rune_at(src, q)
		if c == '\r' || c == '\n' || !shared.is_space(c) {
			break
		}
		q += shared.width_at(src, q)
	}
	if q < len(src) && src[q] != '\r' && src[q] != '\n' {
		return -1
	}
	return shared.skip_spaces(src, q)
}

// Follows the lexer Jison compiles from c4Diagram.jison: its rule order, its start conditions,
// and what it returns once the input runs out in each of them.
tokenize :: proc(src: string) -> Tokens {
	n := len(src)
	tokens := Tokens {
		types  = make([dynamic]T),
		starts = make([dynamic]int),
		ends   = make([dynamic]int),
	}
	state := S.INITIAL
	acc_value := T.acc_title_value
	p := 0
	done := false
	// Where the next `direction` is; -2 until the first search. The upstream makes the search
	// inside the loop on purpose (an engine ran it again for every statement otherwise).
	dir_next := -2
	line_end := -1
	dir_failed := 0

	emit :: proc(tokens: ^Tokens, p: ^int, type: T, s, e: int) {
		append(&tokens.types, type)
		append(&tokens.starts, s)
		append(&tokens.ends, e)
		p^ = e
	}
	up_to :: proc(src: string, ch: byte, from: int) -> int {
		if from >= len(src) {
			return len(src)
		}
		q := strings.index_byte(src[from:], ch)
		return q == -1 ? len(src) : from + q
	}
	// `word\s[^#\n;]+`
	statement :: proc(src: string, tokens: ^Tokens, p: ^int, word: string, type: T) -> bool {
		q := p^ + len(word)
		if !strings.has_prefix(src[p^:], word) || !shared.is_space(shared.rune_at(src, q)) {
			return false
		}
		q += shared.width_at(src, q)
		from := q
		for q < len(src) {
			c := src[q]
			if c == '#' || c == '\n' || c == ';' {
				break
			}
			q += 1
		}
		if q == from {
			return false
		}
		emit(tokens, p, type, p^, q)
		return true
	}
	byte_at :: proc(src: string, q: int) -> int {
		return q < len(src) ? int(src[q]) : -1
	}

	for {
		// Jison notes the end of input one call before it reports it, so a rule that matches
		// nothing gets one last turn.
		if done {
			emit(&tokens, &p, .END, n, n)
			break
		}
		if p >= n {
			done = true
		}
		c := byte_at(src, p)

		if state == .INITIAL {
			if p >= n {
				emit(&tokens, &p, .EOF, n, n)
				continue
			}
			if dir_next != -1 && p >= dir_failed {
				if dir_next < p {
					at := strings.index(src[p:], "direction")
					dir_next = at == -1 ? -1 : p + at
				}
				if dir_next != -1 {
					if line_end < p {
						line_end = line_end_at(src, p)
					}
					if dir_next < line_end {
						matched := false
						for i := 0; i < 4 && !matched; i += 1 {
							end := direction_end(src, p, line_end, DIRECTIONS[i])
							if end != -1 {
								emit(&tokens, &p, T(int(T.direction_tb) + i), p, end)
								matched = true
							}
						}
						if matched {
							continue
						}
						// No direction statement starts anywhere in the rest of this line either.
						dir_failed = line_end
					}
				}
			}
			if c == 't' {
				if end := bare_title_end(src, p); end != -1 {
					p = end
					continue
				}
				if statement(src, &tokens, &p, "title", .title) {
					continue
				}
			}
			if c == 'a' {
				if statement(src, &tokens, &p, "accDescription", .accDescription) {
					continue
				}
				title := strings.has_prefix(src[p:], "accTitle")
				if title || strings.has_prefix(src[p:], "accDescr") {
					q := shared.skip_spaces(src, p + 8)
					d := byte_at(src, q)
					if d == ':' {
						emit(&tokens, &p, title ? .acc_title : .acc_descr, p, shared.skip_spaces(src, q + 1))
						acc_value = title ? .acc_title_value : .acc_descr_value
						state = .acc
						continue
					}
					if d == '{' && !title {
						p = shared.skip_spaces(src, q + 1)
						state = .acc_descr_multiline
						continue
					}
				}
			}
			if c == '%' && byte_at(src, p + 1) == '%' {
				// A comment takes the line breaks after it, so no NEWLINE follows.
				q := up_to(src, '\n', p + 2)
				for q < n && (src[q] == '\n' || src[q] == '\r') {
					q += 1
				}
				p = q
				continue
			}
			if shared.is_space(shared.rune_at(src, p)) {
				q := p
				last := -1
				for q < n {
					d := shared.rune_at(src, q)
					if !shared.is_space(d) {
						break
					}
					if d == '\n' {
						last = q
					}
					q += shared.width_at(src, q)
				}
				if last != -1 {
					emit(&tokens, &p, .NEWLINE, p, last + 1)
				} else {
					p = q
				}
				continue
			}
			if c == '{' {
				emit(&tokens, &p, .LBRACE, p, p + 1)
				continue
			}
			if c == '}' {
				emit(&tokens, &p, .RBRACE, p, p + 1)
				continue
			}
			if shared.is_word(rune(c)) {
				q := p + 1
				for q < n && shared.is_word(rune(src[q])) {
					q += 1
				}
				if q - p <= 19 {
					if type, ok := keyword(src[p:q]); ok {
						if type > .C4_DEPLOYMENT {
							state = .struct_
						}
						emit(&tokens, &p, type, p, q)
						continue
					}
				}
			}
			emit(&tokens, &p, .ERROR, p, p)
			break
		}

		if state == .struct_ {
			if p >= n {
				emit(&tokens, &p, .EOF_IN_STRUCT, n, n)
			} else if c == '(' {
				q := p + 1
				for byte_at(src, q) == ' ' {
					q += 1
				}
				if byte_at(src, q) == ',' {
					emit(&tokens, &p, .ATTRIBUTE_EMPTY, p, q + 1)
				} else {
					p += 1
				}
				state = .attribute
			} else if c == ')' {
				p += 1
				state = .INITIAL
			} else {
				emit(&tokens, &p, .ERROR, p, p)
				break
			}
			continue
		}

		if state == .attribute {
			if p >= n {
				continue
			}
			if c == ')' {
				p += 1
				state = .INITIAL
			} else if c == ',' {
				if byte_at(src, p + 1) == ',' {
					emit(&tokens, &p, .ATTRIBUTE_EMPTY, p, p + 2)
				} else {
					p += 1
				}
			} else {
				q := p
				for byte_at(src, q) == ' ' {
					q += 1
				}
				d := byte_at(src, q)
				if d == '"' {
					if byte_at(src, q + 1) == '"' {
						emit(&tokens, &p, .ATTRIBUTE_EMPTY, p, q + 2)
					} else {
						p = q + 1
						state = .string_
					}
				} else if d == '$' {
					p = q + 1
					state = .string_kv
				} else {
					// An unquoted value runs to the next comma, through closing parentheses and line breaks.
					emit(&tokens, &p, .STR, p, up_to(src, ',', p))
				}
			}
			continue
		}

		if state == .string_ {
			if c == '"' {
				p += 1
				state = .attribute
			} else {
				emit(&tokens, &p, .STR, p, up_to(src, '"', p))
			}
			continue
		}

		if state == .string_kv {
			emit(&tokens, &p, .STR_KEY, p, up_to(src, '=', p))
			state = .string_kv_key
			continue
		}

		if state == .string_kv_key {
			if p >= n {
				continue
			}
			q := p + 1
			if c == '=' {
				for byte_at(src, q) == ' ' {
					q += 1
				}
			}
			if c != '=' || byte_at(src, q) != '"' {
				emit(&tokens, &p, .ERROR, p, p)
				break
			}
			p = q + 1
			state = .string_kv_value
			continue
		}

		if state == .string_kv_value {
			if p >= n {
				continue
			}
			if c == '"' {
				p += 1
				state = .attribute
			} else {
				emit(&tokens, &p, .STR_VALUE, p, up_to(src, '"', p))
			}
			continue
		}

		if state == .acc {
			emit(&tokens, &p, acc_value, p, up_to(src, '\n', p))
			state = .INITIAL
			continue
		}

		if c == '}' {
			p += 1
			state = .INITIAL
		} else {
			emit(&tokens, &p, .acc_descr_multiline_value, p, up_to(src, '}', p))
		}
	}

	return tokens
}
