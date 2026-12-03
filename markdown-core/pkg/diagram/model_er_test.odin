// The model of each input of diagrams/er/testdata/model.json, compared with the one the upstream
// parses, or the error: the entities, relationships, classes, subgraphs and the rest.
// diagrams/er/testdata/make_model.mjs writes the file, and says how to run it. No upstream file.
package diagram

import "core:mem/virtual"
import "core:strings"
import "core:testing"
import er "diagrams/er"
import shared "shared"

@(private = "file")
ER_MODEL_JSON :: #load("diagrams/er/testdata/model.json", string)

// The `dumpModel` of the generator.
@(private = "file")
dump_er_model :: proc(db: ^er.Er_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	text(&b, "direction", db.direction, true)
	maybe_string(&b, "title", db.title)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	key(&b, "entities")
	strings.write_byte(&b, '[')
	for name, i in db.entity_keys {
		e := db.entities[name]
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		text(&b, "name", name, true)
		text(&b, "id", e.id)
		text(&b, "label", e.label)
		text(&b, "alias", e.alias)
		key(&b, "attributes")
		strings.write_byte(&b, '[')
		for a, k in e.attributes {
			if k > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_byte(&b, '{')
			text(&b, "type", a.type, true)
			text(&b, "name", a.name)
			strings_field(&b, "keys", a.keys)
			text(&b, "comment", a.comment)
			strings.write_byte(&b, '}')
		}
		strings.write_byte(&b, ']')
		text(&b, "cssClasses", e.css_classes)
		strings_field(&b, "cssStyles", e.css_styles[:])
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "relationships")
	strings.write_byte(&b, '[')
	for r, i in db.relationships {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		text(&b, "entityA", r.entity_a, true)
		text(&b, "roleA", r.role_a)
		text(&b, "entityB", r.entity_b)
		key(&b, "relSpec")
		strings.write_byte(&b, '{')
		text(&b, "cardA", r.rel_spec.card_a, true)
		text(&b, "relType", r.rel_spec.rel_type)
		text(&b, "cardB", r.rel_spec.card_b)
		strings.write_string(&b, "}}")
	}
	strings.write_byte(&b, ']')
	key(&b, "classes")
	strings.write_byte(&b, '[')
	for id, i in db.class_keys {
		c := db.classes[id]
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		text(&b, "id", c.id, true)
		strings_field(&b, "styles", c.styles[:])
		strings_field(&b, "textStyles", c.text_styles[:])
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "subgraphs")
	strings.write_byte(&b, '[')
	for s, i in db.subgraphs {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		text(&b, "id", s.id, true)
		strings_field(&b, "nodes", s.nodes[:])
		text(&b, "title", s.title)
		strings_field(&b, "classes", s.classes[:])
		strings_field(&b, "cssStyles", s.css_styles[:])
		maybe_string(&b, "dir", s.dir)
		text(&b, "labelType", s.label_type)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of an ER diagram, or the error, as the generator's `dump` writes it.
@(private = "file")
dump_er :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_er_model((^er.Er_Db)(parsed.model))
}

@(test)
er_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, ER_MODEL_JSON, dump_er)
}

// A class definition with a long list of names and of declarations, on many entities: the
// stored and the copied declarations have a limit, so a short text cannot fill the memory.
@(test)
er_style_copies_are_bounded :: proc(t: ^testing.T) {
	arena: virtual.Arena
	_ = virtual.arena_init_growing(&arena)
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	register_all()
	b := strings.builder_make()
	strings.write_string(&b, "erDiagram\n")
	for i in 0 ..< 1000 {
		strings.write_string(&b, "E")
		strings.write_int(&b, i)
		strings.write_string(&b, "\n")
	}
	strings.write_string(&b, "classDef ")
	strings.write_string(&b, strings.repeat("default,", 999))
	strings.write_string(&b, "default ")
	strings.write_string(&b, strings.repeat("fill:red,", 999))
	strings.write_string(&b, "fill:red\n")
	_, err := render_into(strings.to_string(b), {}, context.allocator)
	testing.expect(t, err != nil && err.code == .Limit)
	testing.expect(t, arena.total_used < 256 * 1024 * 1024)
	_, fine := render_into("erDiagram\nA\nB\nclassDef default fill:red,stroke:blue\n", {}, context.allocator)
	testing.expect(t, fine == nil)
}
