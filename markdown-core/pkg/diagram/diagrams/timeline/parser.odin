// Port of src/diagrams/timeline/parser.ts.
package diagram_timeline

import "core:strings"
import shared "../../shared"

@(private = "file")
STATEMENT :: "'EOF', 'SPACE', 'NEWLINE', 'title', 'acc_title', 'acc_descr', 'acc_descr_multiline_value', 'section', 'period', 'event'"

// `text.substring(k)` where the first `k` units are `k - 1` ASCII characters and one space,
// which can be wider than a byte here.
@(private = "file")
after_space :: proc(text: string, before: int) -> string {
	return text[before + shared.width_at(text, before):]
}

parse_timeline :: proc(src: string, db: ^Timeline_Db) -> ^shared.Error {
	tokens := tokenize(src)
	types, texts, starts := tokens.types[:], tokens.texts[:], tokens.starts[:]

	fail :: proc(src: string, types: []int, starts: []int, i: int, expected: string) -> ^shared.Error {
		got := T(types[i]) == .END ? "1" : TOKEN_NAMES[T(types[i])]
		return shared.syntax_error(
			"timeline",
			src,
			shared.utf16_index(src, starts[i]),
			strings.concatenate({"Expecting ", expected, ", got '", got, "'"}),
		)
	}

	head := T(types[0])
	if head != .timeline && head != .timeline_lr && head != .timeline_td {
		return fail(src, types, starts, 0, "'timeline', 'timeline_lr', 'timeline_td'")
	}
	if head != .timeline {
		set_direction(db, head == .timeline_lr ? "LR" : "TD")
	}

	for i := 1;; i += 1 {
		text := texts[i]
		#partial switch T(types[i]) {
		case .NEWLINE:
		case .title:
			set_diagram_title(get_common_db(db), after_space(text, 5))
		case .acc_title:
			i += 1
			set_acc_title(get_common_db(db), shared.js_trim(texts[i]))
		case .acc_descr:
			i += 1
			set_acc_description(get_common_db(db), shared.js_trim(texts[i]))
		case .acc_descr_multiline_value:
			set_acc_description(get_common_db(db), shared.js_trim(text))
		case .section:
			add_section(db, after_space(text, 7))
		case .period:
			add_task(db, text, 0, "")
		case .event:
			add_event(db, after_space(text, 1)) or_return
		case .EOF:
			return nil
		case:
			return fail(src, types, starts, i, STATEMENT)
		}
	}
}
