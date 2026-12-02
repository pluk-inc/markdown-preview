// Port of src/diagrams/journey/parser.ts.
package diagram_journey

import "core:strings"
import shared "../../shared"

@(private = "file")
STATEMENT :: "'EOF', 'SPACE', 'NEWLINE', 'title', 'acc_title', 'acc_descr', 'acc_descr_multiline_value', 'section', 'taskName'"

// `text.substring(k)` where the first `k` units are a keyword of `k - 1` ASCII letters and one
// space, which can be wider than a byte here.
@(private = "file")
after_keyword :: proc(text: string, letters: int) -> string {
	return text[letters + shared.width_at(text, letters):]
}

parse_journey :: proc(src: string, db: ^Journey_Db) -> ^shared.Error {
	tokens := tokenize(src)
	types, texts, starts := tokens.types[:], tokens.texts[:], tokens.starts[:]

	fail :: proc(src: string, types: []int, starts: []int, i: int, expected: string) -> ^shared.Error {
		got := T(types[i]) == .END ? "1" : TOKEN_NAMES[T(types[i])]
		return shared.syntax_error(
			"journey",
			src,
			shared.utf16_index(src, starts[i]),
			strings.concatenate({"Expecting ", expected, ", got '", got, "'"}),
		)
	}

	if T(types[0]) != .journey {
		return fail(src, types, starts, 0, "'journey'")
	}

	for i := 1;; i += 1 {
		text := texts[i]
		#partial switch T(types[i]) {
		case .NEWLINE:
		case .title:
			set_diagram_title(db, after_keyword(text, 5))
		case .acc_title:
			i += 1
			set_acc_title(db, shared.js_trim(texts[i]))
		case .acc_descr:
			i += 1
			set_acc_description(db, shared.js_trim(texts[i]))
		case .acc_descr_multiline_value:
			set_acc_description(db, shared.js_trim(text))
		case .section:
			add_section(db, after_keyword(text, 7))
		case .taskName:
			i += 1
			if T(types[i]) != .taskData {
				return fail(src, types, starts, i, "'taskData'")
			}
			add_task(db, text, texts[i])
		case .EOF:
			return nil
		case:
			return fail(src, types, starts, i, STATEMENT)
		}
	}
}
