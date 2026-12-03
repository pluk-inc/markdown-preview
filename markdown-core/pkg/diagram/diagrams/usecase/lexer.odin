// Port of src/diagrams/usecase/lexer.ts.
package diagram_usecase

import "core:strings"
import shared "../../shared"
import common "../common"

// The port's offsets are bytes. A character that is not ASCII is one or more bytes of 0x80 and
// above, which the upstream's tests of UTF-16 units treat as the units of such a character do.
Tokens :: struct {
	types:  [dynamic]T,
	starts: [dynamic]int,
	ends:   [dynamic]int,
}

@(private = "file")
WORD :: 1
@(private = "file")
PUNCTUATION :: 2

@(private = "file")
CLASS := #partial [128]u8 {
	'0' ..= '9' = WORD,
	'A' ..= 'Z' = WORD,
	'a' ..= 'z' = WORD,
	'_'         = WORD,
	'!'         = PUNCTUATION,
	'#'         = PUNCTUATION,
	'$'         = PUNCTUATION,
	'&'         = PUNCTUATION,
	'*'         = PUNCTUATION,
	'+'         = PUNCTUATION,
	'/'         = PUNCTUATION,
	'='         = PUNCTUATION,
	'?'         = PUNCTUATION,
	'^'         = PUNCTUATION,
	'|'         = PUNCTUATION,
	'~'         = PUNCTUATION,
}

@(private = "file")
KEYWORD_LENGTH := [?]int{0, 12, 5, 14, 3, 9, 2, 2, 2, 2, 2, 4, 3, 4, 8, 5, 5, 7, 6, 4, 5}

@(private = "file")
is_word :: #force_inline proc "contextless" (c: int) -> bool {
	return c >= 0 && c < 128 && (CLASS[c] & WORD) != 0
}

@(private = "file")
is_blank :: #force_inline proc "contextless" (c: int) -> bool {
	return c == 32 || c == 9
}

@(private = "file")
starts_with :: #force_inline proc "contextless" (src: string, at: int, word: string) -> bool {
	return at + len(word) <= len(src) && src[at:at + len(word)] == word
}

// The keyword that is a prefix of the text at `at`, tried in the order of Mermaid's token list.
// INCLUDE and EXTEND are the only keywords matched without regard to case (the upstream's
// `startsWithNoCase`, `(c | 32) === word`, is `word_at` for a word of lower-case letters).
@(private = "file")
keyword_at :: proc "contextless" (src: string, at: int, c: int) -> T {
	switch c {
	case 97:
		return starts_with(src, at, "actor") ? .ACTOR : .EOF
	case 115:
		return starts_with(src, at, "systemBoundary") ? .SYSTEM_BOUNDARY : starts_with(src, at, "style") ? .STYLE : .EOF
	case 101:
		return starts_with(src, at, "end") ? .END : common.word_at(src, at, "extend") ? .EXTEND : .EOF
	case 69:
		return common.word_at(src, at, "extend") ? .EXTEND : .EOF
	case 100:
		return starts_with(src, at, "direction") ? .DIRECTION : .EOF
	case 84:
		return starts_with(src, at, "TD") ? .TD : starts_with(src, at, "TB") ? .TB : .EOF
	case 66:
		return starts_with(src, at, "BT") ? .BT : .EOF
	case 76:
		return starts_with(src, at, "LR") ? .LR : .EOF
	case 82:
		return starts_with(src, at, "RL") ? .RL : .EOF
	case 110:
		return starts_with(src, at, "note") ? .NOTE : .EOF
	case 102:
		return starts_with(src, at, "for") ? .FOR : starts_with(src, at, "false") ? .FALSE : .EOF
	case 106:
		return starts_with(src, at, "json") ? .JSON : .EOF
	case 99:
		return starts_with(src, at, "classDef") ? .CLASS_DEF : starts_with(src, at, "class") ? .CLASS : .EOF
	case 105, 73:
		return common.word_at(src, at, "include") ? .INCLUDE : .EOF
	case 116:
		return starts_with(src, at, "true") ? .TRUE : .EOF
	case 117:
		return starts_with(src, at, "usecase-beta") ? .USECASE : .EOF
	case:
		return .EOF
	}
}

// The upstream's offsets are UTF-16 units: `offset` is a byte offset of `src`, and the line and
// the column are counted as the upstream counts them, in the source as written.
line_column :: proc(src: string, offset: int) -> (line: int, column: int) {
	text, at := shared.written(src, shared.utf16_index(src, offset))
	end := shared.utf16_offset(text, at)
	line = 1
	line_start := 0
	for i := 0; i < end; i += 1 {
		c := text[i]
		if c != 10 && c != 13 {
			continue
		}
		if c == 13 && i + 1 < end && text[i + 1] == 10 {
			i += 1
		}
		line += 1
		line_start = i + 1
	}
	return line, at - shared.utf16_index(text, line_start) + 1
}

location_text :: proc(src: string, start: int, end: int) -> string {
	line, column := line_column(src, start)
	_, from := shared.written(src, shared.utf16_index(src, start))
	_, to := shared.written(src, shared.utf16_index(src, end))
	return strings.concatenate(
		{"line ", shared.js_int(line), ", column ", shared.js_int(column), " [", shared.js_int(from), ",", shared.js_int(to), ")"},
	)
}

// The end of a quoted string that opens at `at`, or -1 when the line ends first.
@(private = "file")
string_end :: proc "contextless" (src: string, at: int, quote: int) -> int {
	for k := at + 1; k < len(src); k += 1 {
		c := int(src[k])
		if c == quote {
			return k + 1
		}
		if c == 10 || c == 13 {
			return -1
		}
	}
	return -1
}

@(private = "file")
starts_token :: proc "contextless" (src: string, at: int) -> bool {
	c := shared.code_at(src, at)
	if c != 34 && c != 39 {
		return true
	}
	return (c == 34 && shared.code_at(src, at + 1) == 96) || string_end(src, at, c) != -1
}

// Mermaid reports the first character no token starts with, and how many characters its lexer
// skipped before one did.
@(private = "file")
lex_error :: proc(src: string, offset: int, length: int) -> ^shared.Error {
	line, column := line_column(src, offset)
	_, from := shared.written(src, shared.utf16_index(src, offset))
	_, to := shared.written(src, shared.utf16_index(src, offset + length))
	// The character is a quote or a line break: ASCII.
	return shared.new_error(
		strings.concatenate(
			{
				"Error lexing usecase diagram: unexpected character: ->",
				src[offset:offset + 1],
				"<- at offset: ",
				shared.js_int(from),
				", skipped ",
				shared.js_int(to - from),
				" characters. at line ",
				shared.js_int(line),
				", column ",
				shared.js_int(column),
				" [",
				shared.js_int(from),
				",",
				shared.js_int(to),
				")",
			},
		),
		.Syntax,
		{type = "usecase", line = line, column = column},
	)
}

// Produces the tokens of Mermaid's Chevrotain lexer for use case diagrams: the first pattern in
// its list that matches wins, a keyword gives way to a longer identifier, and `json id@` and `<<`
// switch to modes that read a JSON object and a stereotype.
tokenize :: proc(src: string) -> (tokens: Tokens, err: ^shared.Error) {
	types := make([dynamic]T)
	starts := make([dynamic]int)
	ends := make([dynamic]int)
	n := len(src)
	i := 0
	// Whether only blanks came before on this line, where comments and accessibility lines may start.
	line_start := true
	no_brace := false

	for i < n {
		c := int(src[i])
		if c == 32 || c == 9 {
			i += 1
			continue
		}
		type: T
		end := i + 1
		fresh := false

		if c < 128 && (CLASS[c] & WORD) != 0 {
			type = .EOF
			json: if c == 97 && line_start && starts_with(src, i, "acc") {
				descr := starts_with(src, i + 3, "Descr")
				if descr || starts_with(src, i + 3, "Title") {
					j := i + 8
					for is_blank(shared.code_at(src, j)) {
						j += 1
					}
					next := shared.code_at(src, j)
					if next == 58 {
						type = descr ? .ACC_DESCR_LINE : .ACC_TITLE_LINE
						end = j + 1
						for end < n && src[end] != 10 && src[end] != 13 {
							end += 1
						}
					} else if next == 123 && descr && !no_brace {
						close := shared.index_from(src, "}", j + 1)
						if close == -1 {
							no_brace = true
						} else {
							type = .ACC_DESCR_BLOCK
							end = close + 1
						}
					}
				}
			} else if c == 106 && starts_with(src, i, "json") && is_blank(shared.code_at(src, i + 4)) {
				j := i + 5
				for is_blank(shared.code_at(src, j)) {
					j += 1
				}
				id := j
				for is_word(shared.code_at(src, j)) {
					j += 1
				}
				if j <= id {
					break json
				}
				for is_blank(shared.code_at(src, j)) {
					j += 1
				}
				if shared.code_at(src, j) != 64 {
					break json
				}
				j += 1
				for is_blank(shared.code_at(src, j)) {
					j += 1
				}
				if shared.code_at(src, j) != 123 {
					break json
				}
				append(&types, T.JSON_DECLARATION_START)
				append(&starts, i)
				append(&ends, j)
				i = j
				depth := 0
				quoted := false
				escaped := false
				k := j
				for ; k < n; k += 1 {
					ch := src[k]
					if quoted {
						if escaped {
							escaped = false
						} else if ch == 92 {
							escaped = true
						} else if ch == 34 {
							quoted = false
						}
					} else if ch == 34 {
						quoted = true
					} else if ch == 123 {
						depth += 1
					} else if ch == 125 {
						depth -= 1
						if depth == 0 {
							break
						}
					}
				}
				append(&types, k < n ? T.JSON_OBJECT_LITERAL : T.UNCLOSED_JSON_OBJECT_LITERAL)
				append(&starts, j)
				i = k < n ? k + 1 : n
				append(&ends, i)
				line_start = false
				continue
			}
			if type == .EOF {
				for end < n && is_word(int(src[end])) {
					end += 1
				}
				keyword := keyword_at(src, i, c)
				if keyword != .EOF {
					// A keyword that is only the start of a longer word is an identifier.
					if keyword == .USECASE || end - i == KEYWORD_LENGTH[keyword] {
						type = keyword
						end = i + KEYWORD_LENGTH[keyword]
					} else {
						type = .IDENTIFIER
					}
				} else if (c == 111 || c == 120) && shared.code_at(src, i + 1) == 45 && shared.code_at(src, i + 2) == 45 {
					type = c == 111 ? .BACKWARD_CIRCLE : .BACKWARD_CROSS
					end = i + 3
				} else if shared.is_digit(rune(c)) {
					// `1mg` is an identifier, and `1.5px` is a number because the identifier stops at the dot.
					digits := i + 1
					for shared.is_digit(rune(shared.code_at(src, digits))) {
						digits += 1
					}
					if shared.code_at(src, digits) == 46 && shared.is_digit(rune(shared.code_at(src, digits + 1))) {
						type = .NUMBER
						end = digits + 2
						for shared.is_digit(rune(shared.code_at(src, end))) {
							end += 1
						}
						for shared.is_letter(rune(shared.code_at(src, end))) {
							end += 1
						}
					} else {
						type = .IDENTIFIER
					}
				} else {
					type = .IDENTIFIER
					for shared.code_at(src, end) == 45 && is_word(shared.code_at(src, end + 1)) {
						type = .CSS_IDENTIFIER
						end += 2
						for is_word(shared.code_at(src, end)) {
							end += 1
						}
					}
				}
			}
		} else if c == 10 {
			type = .NEWLINE
			fresh = true
		} else if c == 13 {
			type = .NEWLINE
			fresh = true
			if shared.code_at(src, end) == 10 {
				end += 1
			}
		} else if c == 34 || c == 39 {
			if c == 34 && shared.code_at(src, i + 1) == 96 {
				close := shared.index_from(src, "`\"", i + 2)
				type = close == -1 ? .UNCLOSED_MARKDOWN_STRING : .MARKDOWN_STRING
				end = close == -1 ? n : close + 2
			} else {
				type = .PLAIN_STRING
				end = string_end(src, i, c)
				if end == -1 {
					resume := i + 1
					for resume < n && !starts_token(src, resume) {
						resume += 1
					}
					return {}, lex_error(src, i, resume - i)
				}
			}
		} else if c == 37 {
			if line_start && shared.code_at(src, end) == 37 {
				type = .COMMENT
				for end < n && src[end] != 10 && src[end] != 13 {
					end += 1
				}
			} else {
				type = .PERCENT
			}
		} else if c == 45 {
			if shared.code_at(src, end) != 45 {
				type = .DASH
			} else {
				for shared.code_at(src, end) == 45 {
					end += 1
				}
				next := shared.code_at(src, end)
				two := end - i == 2
				if two && next == 124 && shared.code_at(src, end + 1) == 62 {
					type = .GENERALIZATION
					end += 2
				} else if next == 62 {
					type = .FORWARD_SOLID
					end += 1
				} else if two && (next == 111 || next == 120) {
					type = next == 111 ? .FORWARD_CIRCLE : .FORWARD_CROSS
					end += 1
				} else {
					type = .MARKERLESS_SOLID
				}
			}
		} else if c == 46 {
			next := shared.code_at(src, end)
			if next == 46 && shared.code_at(src, end + 1) == 62 {
				type = .DEPENDENCY_ARROW
				end += 2
			} else if shared.is_digit(rune(next)) {
				type = .NUMBER
				for shared.is_digit(rune(shared.code_at(src, end))) {
					end += 1
				}
				for shared.is_letter(rune(shared.code_at(src, end))) {
					end += 1
				}
			} else {
				type = .DOT
			}
		} else if c == 60 {
			if shared.code_at(src, end) == 60 {
				append(&types, T.STEREOTYPE_START)
				append(&starts, i)
				append(&ends, i + 2)
				line_start = false
				i += 2
				if i >= n {
					break
				}
				if shared.code_at(src, i) == 62 && shared.code_at(src, i + 1) == 62 {
					type = .STEREOTYPE_END
					end = i + 2
				} else {
					close := i
					found := false
					for ; close < n; close += 1 {
						ch := src[close]
						if ch == 10 || ch == 13 {
							break
						}
						if ch == 62 && shared.code_at(src, close + 1) == 62 {
							found = true
							break
						}
					}
					if found && shared.js_trim(src[i:close]) != "" {
						append(&types, T.STEREOTYPE_TEXT)
						append(&starts, i)
						append(&ends, close)
						type = .STEREOTYPE_END
						i = close
						end = close + 2
					} else {
						for close < n && src[close] != 10 && src[close] != 13 {
							close += 1
						}
						if close == i {
							for close < n && (src[close] == 10 || src[close] == 13) {
								close += 1
							}
							return {}, lex_error(src, i, close - i)
						}
						type = .UNCLOSED_STEREOTYPE_TEXT
						end = close
					}
				}
			} else if shared.code_at(src, end) == 45 && shared.code_at(src, end + 1) == 45 {
				type = .BACKWARD_SOLID
				end += 2
				for shared.code_at(src, end) == 45 {
					end += 1
				}
			} else {
				type = .LABEL_PUNCTUATION
			}
		} else if c == 58 {
			if shared.code_at(src, end) == 58 && shared.code_at(src, end + 1) == 58 {
				type = .CLASS_SEPARATOR
				end += 2
			} else {
				type = .COLON
			}
		} else if c == 64 {
			if shared.code_at(src, end) == 123 {
				type = .METADATA_START
				end += 1
			} else {
				type = .AT
			}
		} else if c == 123 {
			type = .LBRACE
		} else if c == 125 {
			type = .RBRACE
		} else if c == 91 {
			type = .LBRACKET
		} else if c == 93 {
			type = .RBRACKET
		} else if c == 40 {
			type = .LPAREN
		} else if c == 41 {
			type = .RPAREN
		} else if c == 44 {
			type = .COMMA
		} else if c == 35 {
			for shared.is_hex(rune(shared.code_at(src, end))) {
				end += 1
			}
			type = end > i + 1 ? .HASH_COLOR : .CSS_PUNCTUATION
		} else if c == 92 {
			if shared.code_at(src, end) == 44 {
				type = .CSS_ESCAPED_COMMA
				end += 1
			} else {
				type = .LABEL_PUNCTUATION
			}
		} else if c < 127 && c > 32 {
			type = (CLASS[c] & PUNCTUATION) != 0 ? .CSS_PUNCTUATION : .LABEL_PUNCTUATION
		} else {
			type = .LABEL_SYMBOL
			for end < n {
				ch := src[end]
				if (ch >= 32 && ch < 127) || ch == 9 || ch == 10 || ch == 13 {
					break
				}
				end += 1
			}
		}

		append(&types, type)
		append(&starts, i)
		append(&ends, end)
		i = end
		line_start = fresh
	}

	for _ in 0 ..< 3 {
		append(&types, T.EOF)
		append(&starts, n)
		append(&ends, n)
	}
	return {types, starts, ends}, nil
}
