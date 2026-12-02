// Port of src/diagrams/class/members.ts.
package diagram_class

import "core:strings"
import shared "../../shared"
import common "../common"

// '#' | '+' | '~' | '-' | ''
Visibility :: string

@(private = "file")
is_visibility :: proc(ch: string) -> bool {
	return ch == "#" || ch == "+" || ch == "~" || ch == "-"
}

Member_Type :: enum u8 {
	Method,
	Attribute,
}

MEMBER_TYPE_NAMES := [Member_Type]string {
	.Method    = "method",
	.Attribute = "attribute",
}

Class_Member :: struct {
	id:          string,
	member_type: Member_Type,
	visibility:  Visibility,
	classifier:  string,
	parameters:  string,
	return_type: string,
}

// The upstream's constructor.
class_member_make :: proc(input: string, member_type: Member_Type) -> ^Class_Member {
	m := new(Class_Member)
	m.member_type = member_type
	// Mermaid throws a TypeError for a method with no opening parenthesis, such as `run)`.
	// It is kept here as an attribute, so it is shown as written.
	if member_type != .Method || !parse_method(m, input) {
		parse_attribute(m, input)
	}
	m.id = strings.has_prefix(m.id, " ") ? strings.concatenate({" ", shared.js_trim(m.id)}) : shared.js_trim(m.id)
	return m
}

// The first character of a line, as `input[start]` reads one UTF-16 unit: only an ASCII
// character is ever compared, so the whole character is taken.
@(private = "file")
char_at :: proc(input: string, at: int) -> string {
	return input[at:at + shared.width_at(input, at)]
}

// The same split as Mermaid's /([#+~-])?(.+)\((.*)\)([\s$*])?(.*)([$*])?/, found in one pass:
// the first line with an opening parenthesis after its first character and a closing one later.
@(private = "file")
parse_method :: proc(m: ^Class_Member, input: string) -> bool {
	n := len(input)
	for start := 0; start < n; {
		end := start
		for end < n && !shared.is_line_end(shared.rune_at(input, end)) {
			end += shared.width_at(input, end)
		}
		close := end - 1
		for close > start && input[close] != ')' {
			close -= 1
		}
		open := close - 1
		for open > start && input[open] != '(' {
			open -= 1
		}
		if open > start {
			first := char_at(input, start)
			visible := is_visibility(first) && open > start + 1
			if visible {
				m.visibility = first
			}
			m.id = input[visible ? start + 1 : start:open]
			m.parameters = shared.js_trim(input[open + 1:close])
			rest := close + 1
			classifier := ""
			if rest < n {
				next := shared.rune_at(input, rest)
				if next == '$' || next == '*' || shared.is_space(next) {
					classifier = shared.is_space(next) ? "" : input[rest:rest + 1]
					rest += shared.width_at(input, rest)
				}
			}
			stop := rest
			for stop < n && !shared.is_line_end(shared.rune_at(input, stop)) {
				stop += shared.width_at(input, stop)
			}
			m.return_type = shared.js_trim(input[rest:stop])
			if classifier == "" {
				last := m.return_type[max(0, len(m.return_type) - 1):]
				if last == "$" || last == "*" {
					classifier = last
					m.return_type = m.return_type[:len(m.return_type) - 1]
				}
			}
			m.classifier = classifier
			return true
		}
		start = end + shared.width_at(input, end)
	}
	m.member_type = .Attribute
	return false
}

@(private = "file")
parse_attribute :: proc(m: ^Class_Member, input: string) {
	first := len(input) > 0 ? char_at(input, 0) : ""
	last := input[max(0, len(input) - 1):]
	if is_visibility(first) {
		m.visibility = first
	}
	if last == "$" || last == "*" {
		m.classifier = last
	}
	m.id = input[m.visibility == "" ? 0 : 1:m.classifier == "" ? len(input) : len(input) - 1]
}

Display_Details :: struct {
	display_text: string,
	css_style:    string,
}

get_display_details :: proc(m: ^Class_Member) -> Display_Details {
	display_text := strings.concatenate({m.visibility, common.parse_generic_types(m.id)})
	if m.member_type == .Method {
		display_text = strings.concatenate({display_text, "(", common.parse_generic_types(shared.js_trim(m.parameters)), ")"})
		if m.return_type != "" {
			display_text = strings.concatenate({display_text, " : ", common.parse_generic_types(m.return_type)})
		}
	}
	return {shared.js_trim(display_text), parse_classifier(m)}
}

parse_classifier :: proc(m: ^Class_Member) -> string {
	return m.classifier == "*" ? "font-style:italic;" : m.classifier == "$" ? "text-decoration:underline;" : ""
}
