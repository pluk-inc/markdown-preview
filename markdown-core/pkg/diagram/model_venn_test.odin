// The model of each input of diagrams/venn/testdata/model.json, compared with the one the
// upstream parses, or the error: the title, the sets and overlaps, the texts and the styles.
// diagrams/venn/testdata/make_model.mjs writes the file, and says how to run it. No upstream
// file.
package diagram

import "core:strings"
import "core:testing"
import venn "diagrams/venn"
import shared "shared"

@(private = "file")
VENN_MODEL_JSON :: #load("diagrams/venn/testdata/model.json", string)

@(private = "file")
string_list :: proc(b: ^strings.Builder, name: string, list: []string, first := false) {
	key(b, name, first)
	strings.write_byte(b, '[')
	for s, i in list {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		strings.write_string(b, shared.json_quote(s))
	}
	strings.write_byte(b, ']')
}

// The `dumpModel` of the venn generator.
@(private = "file")
dump_venn_model :: proc(db: ^venn.Venn_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", db.title, true)
	key(&b, "subsets")
	strings.write_byte(&b, '[')
	for s, i in db.subsets {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		string_list(&b, "sets", s.sets, true)
		key(&b, "size")
		strings.write_string(&b, shared.dump_value(s.size))
		maybe_string(&b, "label", s.label)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "textNodes")
	strings.write_byte(&b, '[')
	for t, i in db.text_nodes {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		string_list(&b, "sets", t.sets, true)
		maybe_string(&b, "id", t.id)
		maybe_string(&b, "label", t.label)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "styles")
	strings.write_byte(&b, '[')
	for s, i in db.styles {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		string_list(&b, "targets", s.targets, true)
		key(&b, "styles")
		strings.write_byte(&b, '[')
		for e, k in s.styles {
			if k > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_byte(&b, '[')
			strings.write_string(&b, shared.json_quote(e[0]))
			strings.write_byte(&b, ',')
			strings.write_string(&b, shared.json_quote(e[1]))
			strings.write_byte(&b, ']')
		}
		strings.write_byte(&b, ']')
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a venn diagram, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_venn :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_venn_model((^venn.Venn_Db)(parsed.model))
}

@(test)
venn_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, VENN_MODEL_JSON, dump_venn)
}
