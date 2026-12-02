// Port of src/diagrams/gantt/parser.ts.
package diagram_gantt

import "core:strings"
import shared "../../shared"

// The calls the grammar's actions make, under Mermaid's names, are the procedures of `Gantt_Db`
// (db.odin): the upstream's `GanttBuilder` interface has one implementation.

@(private = "file")
WEEKDAY_NAMES := [7]string{"monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"}

@(private = "file")
LINE :: "'EOF', 'SPACE', 'NL', 'weekday_monday', 'weekday_tuesday', 'weekday_wednesday', 'weekday_thursday', " +
	"'weekday_friday', 'weekday_saturday', 'weekday_sunday', 'weekend_friday', 'weekend_saturday', 'dateFormat', " +
	"'inclusiveEndDates', 'topAxis', 'axisFormat', 'tickInterval', 'excludes', 'includes', 'todayMarker', 'title', " +
	"'acc_title', 'acc_descr', 'acc_descr_multiline_value', 'section', 'taskTxt', 'click'"

// Tokens that can start a line, which are also the only ones that can follow a complete statement.
@(private = "file")
STARTS_LINE :: bit_set[T]{
	.weekday_monday,
	.weekday_tuesday,
	.weekday_wednesday,
	.weekday_thursday,
	.weekday_friday,
	.weekday_saturday,
	.weekday_sunday,
	.weekend_friday,
	.weekend_saturday,
	.EOF,
	.NL,
	.dateFormat,
	.inclusiveEndDates,
	.topAxis,
	.axisFormat,
	.tickInterval,
	.excludes,
	.includes,
	.todayMarker,
	.title,
	.acc_title,
	.acc_descr,
	.acc_descr_multiline_value,
	.section,
	.taskTxt,
	.click,
}

@(private = "file")
Parser :: struct {
	src:    string,
	types:  []T,
	texts:  []string,
	starts: []int,
	i:      int,
}

// The type at an index: the lexer that stops at a directive gives no END, and the upstream reads
// undefined past the end, which no test matches.
@(private = "file")
type_at :: proc(p: ^Parser, i: int) -> Maybe(T) {
	return i < len(p.types) ? p.types[i] : nil
}

@(private = "file")
fail :: proc(p: ^Parser, expected: string) -> ^shared.Error {
	t, _ := type_at(p, p.i).?
	at := shared.utf16_index(p.src, p.i < len(p.starts) ? p.starts[p.i] : len(p.src))
	return shared.syntax_error(
		"gantt",
		p.src,
		at,
		strings.concatenate({"Expecting ", expected, ", got '", t == .END ? "1" : TOKEN_NAMES[t], "'"}),
	)
}

// Mermaid's parser runs a statement's action only after seeing that the next token can follow it.
@(private = "file")
end :: proc(p: ^Parser, also := "") -> ^shared.Error {
	t, ok := type_at(p, p.i).?
	if !ok || t not_in STARTS_LINE {
		return fail(p, strings.concatenate({LINE, also}))
	}
	return nil
}

@(private = "file")
is :: proc(p: ^Parser, type: T) -> bool {
	t, ok := type_at(p, p.i).?
	return ok && t == type
}

// `text.slice(n)`, in UTF-16 units.
@(private = "file")
after :: proc(text: string, n: int) -> string {
	return text[shared.utf16_offset(text, n):]
}

parse_gantt :: proc(src: string, db: ^Gantt_Db) -> ^shared.Error {
	tokens := tokenize(src)
	p := Parser {
		src    = src,
		types  = tokens.types[:],
		texts  = tokens.texts[:],
		starts = tokens.starts[:],
	}

	if !is(&p, .gantt) {
		return fail(&p, "'gantt'")
	}
	p.i += 1

	for {
		t, ok := type_at(&p, p.i).?
		if !ok || t not_in STARTS_LINE {
			return fail(&p, LINE)
		}
		text := p.texts[p.i]
		p.i += 1
		#partial switch t {
		case .EOF:
			if is(&p, .END) {
				return nil
			}
			end(&p) or_return
		case .NL:
		case .dateFormat:
			end(&p) or_return
			set_date_format(db, after(text, 11))
		case .inclusiveEndDates:
			end(&p) or_return
			enable_inclusive_end_dates(db)
		case .topAxis:
			end(&p) or_return
			top_axis(db)
		case .axisFormat:
			end(&p) or_return
			set_axis_format(db, after(text, 11))
		case .tickInterval:
			end(&p) or_return
			set_tick_interval(db, after(text, 13))
		case .excludes:
			end(&p) or_return
			set_excludes(db, after(text, 9))
		case .includes:
			end(&p) or_return
			set_includes(db, after(text, 9))
		case .todayMarker:
			end(&p) or_return
			set_today_marker(db, after(text, 12))
		case .weekend_friday:
			end(&p) or_return
			set_weekend(db, "friday")
		case .weekend_saturday:
			end(&p) or_return
			set_weekend(db, "saturday")
		case .title:
			end(&p) or_return
			set_diagram_title(db, after(text, 6))
		case .acc_title:
			if !is(&p, .acc_title_value) {
				return fail(&p, "'acc_title_value'")
			}
			value := p.texts[p.i]
			p.i += 1
			end(&p) or_return
			set_acc_title(db, shared.js_trim(value))
		case .acc_descr:
			if !is(&p, .acc_descr_value) {
				return fail(&p, "'acc_descr_value'")
			}
			value := p.texts[p.i]
			p.i += 1
			end(&p) or_return
			set_acc_description(db, shared.js_trim(value))
		case .acc_descr_multiline_value:
			end(&p) or_return
			set_acc_description(db, shared.js_trim(text))
		case .section:
			end(&p) or_return
			add_section(db, after(text, 8))
		case .taskTxt:
			if !is(&p, .taskData) {
				return fail(&p, "'taskData'")
			}
			data := p.texts[p.i]
			p.i += 1
			end(&p) or_return
			add_task(db, text, data) or_return
		case .click:
			name: Maybe(string)
			args: Maybe(string)
			href: Maybe(string)
			if is(&p, .callbackname) {
				name = p.texts[p.i]
				p.i += 1
				if is(&p, .callbackargs) {
					args = p.texts[p.i]
					p.i += 1
				}
				if is(&p, .href) {
					href = p.texts[p.i]
					p.i += 1
					end(&p) or_return
				} else {
					end(&p, args == nil ? ", 'callbackargs', 'href'" : ", 'href'") or_return
				}
			} else if is(&p, .href) {
				href = p.texts[p.i]
				p.i += 1
				if is(&p, .callbackname) {
					name = p.texts[p.i]
					p.i += 1
					if is(&p, .callbackargs) {
						args = p.texts[p.i]
						p.i += 1
						end(&p) or_return
					} else {
						end(&p, ", 'callbackargs'") or_return
					}
				} else {
					end(&p, ", 'callbackname'") or_return
				}
			} else {
				return fail(&p, "'callbackname', 'href'")
			}
			if n, has := name.?; has {
				set_click_event(db, text, n, args)
			}
			if h, has := href.?; has {
				set_link(db, text, h)
			}
		case:
			end(&p) or_return
			set_weekday(db, WEEKDAY_NAMES[int(t) - int(T.weekday_monday)])
		}
	}
}
