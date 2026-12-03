// The model of each input of diagrams/cynefin/testdata/model.json, compared with the one the
// upstream parses, or the error: the title, the accessible title and description, the domains
// with their items, and the transitions. diagrams/cynefin/testdata/make_model.mjs writes the
// file, and says how to run it. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import cynefin "diagrams/cynefin"
import shared "shared"

@(private = "file")
MODEL_JSON :: #load("diagrams/cynefin/testdata/model.json", string)

// The generator's `dumpModel`.
@(private = "file")
dump_model :: proc(m: ^cynefin.Cynefin_Model) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", m.title, true)
	maybe_string(&b, "accTitle", m.acc_title)
	maybe_string(&b, "accDescr", m.acc_descr)
	key(&b, "domains")
	strings.write_byte(&b, '[')
	for d, i in m.domains {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "key", cynefin.DOMAIN_NAMES[d.name], true)
		maybe_string(&b, "name", cynefin.DOMAIN_NAMES[d.name])
		key(&b, "items")
		strings.write_byte(&b, '[')
		for item, j in d.items {
			if j > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_string(&b, shared.json_quote(item.label))
		}
		strings.write_string(&b, "]}")
	}
	strings.write_byte(&b, ']')
	key(&b, "transitions")
	strings.write_byte(&b, '[')
	for t, i in m.transitions {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "from", cynefin.DOMAIN_NAMES[t.from], true)
		maybe_string(&b, "to", cynefin.DOMAIN_NAMES[t.to])
		maybe_string(&b, "label", t.label)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "]}")
	return strings.to_string(b)
}

@(private = "file")
dump :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^cynefin.Cynefin_Model)(parsed.model))
}

@(test)
cynefin_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, MODEL_JSON, dump)
}
