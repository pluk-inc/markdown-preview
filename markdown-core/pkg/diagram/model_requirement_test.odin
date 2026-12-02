// The model of each input of diagrams/requirement/testdata/model.json, compared with the one the
// upstream parses, or the error: the direction, the requirements, the elements, the relations
// and the classes. diagrams/requirement/testdata/make_model.mjs writes the file, and says how
// to run it. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import requirement "diagrams/requirement"
import shared "shared"

@(private = "file")
REQUIREMENT_MODEL_JSON :: #load("diagrams/requirement/testdata/model.json", string)

// `[key, value]`, an entry of a `Map` as the generator writes it.
@(private = "file")
entry_start :: proc(b: ^strings.Builder, i: int, k: string) {
	if i > 0 {
		strings.write_byte(b, ',')
	}
	strings.write_byte(b, '[')
	strings.write_string(b, shared.json_quote(k))
	strings.write_string(b, ",{")
}

// The `dumpModel` of the requirement generator.
@(private = "file")
dump_requirement_model :: proc(db: ^requirement.Requirement_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "direction", db.direction, true)
	maybe_string(&b, "title", db.title)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	key(&b, "requirements")
	strings.write_byte(&b, '[')
	for k, i in db.requirement_keys {
		r := db.requirements[k]
		entry_start(&b, i, k)
		maybe_string(&b, "name", r.name, true)
		maybe_string(&b, "type", r.type)
		maybe_string(&b, "requirementId", r.requirement_id)
		maybe_string(&b, "text", r.text)
		maybe_string(&b, "risk", r.risk)
		maybe_string(&b, "verifyMethod", r.verify_method)
		strings_field(&b, "cssStyles", r.css_styles[:])
		strings_field(&b, "classes", r.classes[:])
		strings.write_string(&b, "}]")
	}
	strings.write_byte(&b, ']')
	key(&b, "elements")
	strings.write_byte(&b, '[')
	for k, i in db.element_keys {
		e := db.elements[k]
		entry_start(&b, i, k)
		maybe_string(&b, "name", e.name, true)
		maybe_string(&b, "type", e.type)
		maybe_string(&b, "docRef", e.doc_ref)
		strings_field(&b, "cssStyles", e.css_styles[:])
		strings_field(&b, "classes", e.classes[:])
		strings.write_string(&b, "}]")
	}
	strings.write_byte(&b, ']')
	key(&b, "relations")
	strings.write_byte(&b, '[')
	for r, i in db.relations {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "type", r.type, true)
		maybe_string(&b, "src", r.src)
		maybe_string(&b, "dst", r.dst)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "classes")
	strings.write_byte(&b, '[')
	for k, i in db.class_keys {
		c := db.classes[k]
		entry_start(&b, i, k)
		maybe_string(&b, "id", c.id, true)
		strings_field(&b, "styles", c.styles[:])
		strings_field(&b, "textStyles", c.text_styles[:])
		strings.write_string(&b, "}]")
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a requirement diagram, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_requirement :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_requirement_model((^requirement.Requirement_Db)(parsed.model))
}

@(test)
requirement_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, REQUIREMENT_MODEL_JSON, dump_requirement)
}
