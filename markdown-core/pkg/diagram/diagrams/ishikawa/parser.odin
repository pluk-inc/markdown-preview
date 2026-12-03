// Port of src/diagrams/ishikawa/parser.ts.
package diagram_ishikawa

import "core:strings"
import shared "../../shared"

@(private = "file")
STOP :: "'SPACELINE', 'NL', 'EOF'"

@(private = "file")
fail :: proc(src: string, tokens: ^Tokens, i: int, expected: string) -> ^shared.Error {
	return shared.syntax_error(
		"ishikawa",
		src,
		shared.utf16_index(src, tokens.starts[i]),
		strings.concatenate({"Expecting ", expected, ", got '", TOKEN_NAMES[tokens.types[i]], "'"}),
	)
}

// Follows the parser Jison builds from Mermaid's grammar: blank lines and comments may come first,
// then the keyword and at most one line break, then statements. A statement is a line of text,
// with or without indentation, or a blank line; each is ended by a blank line, a line break or
// the end of the text, and any number of line breaks after that.
parse_ishikawa :: proc(src: string, db: ^Ishikawa_Db) -> ^shared.Error {
	tokens := tokenize(src)
	types := tokens.types[:]
	starts := tokens.starts[:]
	ends := tokens.ends[:]
	i := 0

	if types[i] == .SPACELINE {
		i += 1
		for types[i] == .SPACELINE || types[i] == .NL {
			i += 1
		}
		if types[i] != .ISHIKAWA {
			return fail(src, &tokens, i, "'SPACELINE', 'NL', 'ISHIKAWA'")
		}
	} else if types[i] != .ISHIKAWA {
		return fail(src, &tokens, i, "'SPACELINE', 'ISHIKAWA'")
	}
	i += 1
	if types[i] == .NL {
		i += 1
	}

	for {
		type := types[i]
		if type == .TEXT || (type == .SPACELIST && types[i + 1] == .TEXT) {
			text := type == .TEXT ? i : i + 1
			i = text + 1
			if types[i] != .SPACELINE && types[i] != .NL && types[i] != .EOF {
				return fail(src, &tokens, i, STOP)
			}
			// The indentation in UTF-16 units, as the upstream's offsets count it.
			level := type == .TEXT ? 0 : shared.utf16_len(src[starts[text - 1]:ends[text - 1]])
			add_node(db, level, shared.js_trim(src[starts[text]:ends[text]]))
		} else if type == .SPACELINE || type == .SPACELIST {
			i += 1
			if types[i] != .SPACELINE && types[i] != .NL && types[i] != .EOF {
				return fail(src, &tokens, i, type == .SPACELIST ? strings.concatenate({STOP, ", 'TEXT'"}) : STOP)
			}
		} else {
			return fail(src, &tokens, i, "'SPACELINE', 'SPACELIST', 'TEXT'")
		}
		i += 1
		for types[i] == .NL || types[i] == .EOF {
			i += 1
		}
		if types[i] == .END {
			return nil
		}
	}
}
