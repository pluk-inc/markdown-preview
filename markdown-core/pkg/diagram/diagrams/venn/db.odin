// Port of src/diagrams/venn/db.ts.
package diagram_venn

import "core:slice"
import "core:strings"
import shared "../../shared"

// Mermaid takes one pair of quotes off an id, label or style value.
normalize_text :: proc(text: string) -> string {
	trimmed := shared.js_trim(text)
	return len(trimmed) >= 2 && strings.has_prefix(trimmed, `"`) && strings.has_suffix(trimmed, `"`) ? trimmed[1:len(trimmed) - 1] : trimmed
}

@(private = "file")
normalize_ids :: proc(ids: []string) -> []string {
	out := make([]string, len(ids))
	for id, i in ids {
		out[i] = normalize_text(id)
	}
	slice.stable_sort_by(out, proc(a, b: string) -> bool {return shared.utf16_less(a, b)})
	return out
}

Venn_Db :: struct {
	title:      Maybe(string),
	subsets:    [dynamic]Venn_Subset,
	text_nodes: [dynamic]Venn_Text,
	styles:     [dynamic]Venn_Style,
	known:      map[string]bool,
	current:    Maybe([]string),
	// Whether an indented `text` line belongs to the set or union before it. The lexer reads this.
	indent:     bool,
}

set_diagram_title :: proc(db: ^Venn_Db, title: string) {
	db.title = title
}

// A set without a size gets 10, and an overlap of n sets 10 / n².
add_subset_data :: proc(db: ^Venn_Db, ids: []string, label: Maybe(string), size: Maybe(f64)) {
	sets := normalize_ids(ids)
	db.current = sets
	if len(sets) == 1 {
		db.known[sets[0]] = true
	}
	n := f64(len(ids))
	l: Maybe(string)
	if s, ok := label.?; ok && s != "" {
		l = normalize_text(s)
	}
	append(&db.subsets, Venn_Subset{sets = sets, size = size.? or_else 10 / (n * n), label = l})
}

add_text_data :: proc(db: ^Venn_Db, ids: []string, id: string, label: Maybe(string)) {
	l: Maybe(string)
	if s, ok := label.?; ok && s != "" {
		l = normalize_text(s)
	}
	append(&db.text_nodes, Venn_Text{sets = normalize_ids(ids), id = normalize_text(id), label = l})
}

add_style_data :: proc(db: ^Venn_Db, ids: []string, data: [][2]string) {
	styles := make([dynamic][2]string)
	for entry in data {
		key, value := entry[0], entry[1]
		value = value != "" ? normalize_text(value) : value
		found := false
		for &s in styles {
			if s[0] == key {
				s[1] = value
				found = true
				break
			}
		}
		if !found {
			append(&styles, [2]string{key, value})
		}
	}
	append(&db.styles, Venn_Style{targets = normalize_ids(ids), styles = styles})
}

validate_union_identifiers :: proc(db: ^Venn_Db, ids: []string) -> ^shared.Error {
	unknown := make([dynamic]string)
	for id in ids {
		n := normalize_text(id)
		if !(n in db.known) {
			append(&unknown, n)
		}
	}
	if len(unknown) > 0 {
		return shared.new_error(
			strings.concatenate({"unknown set identifier: ", strings.join(unknown[:], ", ")}),
			.Semantic,
			{type = "venn"},
		)
	}
	return nil
}

get_current_sets :: proc(db: ^Venn_Db) -> Maybe([]string) {
	return db.current
}

get_indent_mode :: proc(db: ^Venn_Db) -> bool {
	return db.indent
}

set_indent_mode :: proc(db: ^Venn_Db, enabled: bool) {
	db.indent = enabled
}
