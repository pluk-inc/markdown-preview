// The model of each input of diagrams/state/testdata/model.json, compared with the one the
// upstream parses, or the error: the documents, states, relations, classes and links, and the
// graph of nodes and edges. diagrams/state/testdata/make_model.mjs writes the file, and says how
// to run it. No upstream file.
package diagram

import "core:mem/virtual"
import "core:strings"
import "core:testing"
import state "diagrams/state"
import shared "shared"

@(private = "file")
STATE_MODEL_JSON :: #load("diagrams/state/testdata/model.json", string)

@(private = "file")
maybe_int :: proc(b: ^strings.Builder, name: string, v: Maybe(int)) {
	key(b, name)
	if n, ok := v.?; ok {
		strings.write_string(b, shared.dump_value(f64(n)))
	} else {
		strings.write_string(b, "undefined")
	}
}

@(private = "file")
string_list :: proc(b: ^strings.Builder, list: []string) {
	strings.write_byte(b, '[')
	for s, i in list {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		strings.write_string(b, shared.json_quote(s))
	}
	strings.write_byte(b, ']')
}

// The `stmt` of the generator.
@(private = "file")
dump_stmt :: proc(b: ^strings.Builder, item: state.Stmt) {
	switch s in item {
	case string:
		strings.write_string(b, shared.json_quote(s))
	case ^state.State_Stmt:
		strings.write_byte(b, '{')
		maybe_string(b, "stmt", "state", true)
		maybe_string(b, "id", s.id)
		maybe_string(b, "type", s.type)
		key(b, "description")
		switch d in s.description {
		case string:
			strings.write_string(b, shared.json_quote(d))
		case []string:
			string_list(b, d)
		case:
			strings.write_string(b, "undefined")
		}
		dynamic_strings(b, "descriptions", s.descriptions)
		key(b, "doc")
		if s.doc == nil {
			strings.write_string(b, "undefined")
		} else {
			dump_doc(b, s.doc[:])
		}
		key(b, "note")
		if s.note == nil {
			strings.write_string(b, "undefined")
		} else {
			strings.write_byte(b, '{')
			maybe_string(b, "position", s.note.position, true)
			maybe_string(b, "text", s.note.text)
			strings.write_byte(b, '}')
		}
		maybe_bool(b, "start", s.start)
		dynamic_strings(b, "classes", s.classes)
		dynamic_strings(b, "styles", s.styles)
		dynamic_strings(b, "textStyles", s.text_styles)
		strings.write_byte(b, '}')
	case ^state.Relation_Stmt:
		strings.write_byte(b, '{')
		maybe_string(b, "stmt", "relation", true)
		key(b, "state1")
		dump_stmt(b, s.state1)
		key(b, "state2")
		dump_stmt(b, s.state2)
		maybe_string(b, "description", s.description)
		strings.write_byte(b, '}')
	case ^state.Click_Stmt:
		strings.write_byte(b, '{')
		maybe_string(b, "stmt", "click", true)
		key(b, "id")
		dump_stmt(b, s.id)
		maybe_string(b, "url", s.url)
		maybe_string(b, "tooltip", s.tooltip)
		strings.write_byte(b, '}')
	case ^state.Class_Def_Stmt:
		strings.write_byte(b, '{')
		maybe_string(b, "stmt", "classDef", true)
		maybe_string(b, "id", s.id)
		maybe_string(b, "classes", s.classes)
		strings.write_byte(b, '}')
	case ^state.Style_Stmt:
		strings.write_byte(b, '{')
		maybe_string(b, "stmt", "style", true)
		maybe_string(b, "id", s.id)
		maybe_string(b, "styleClass", s.style_class)
		strings.write_byte(b, '}')
	case ^state.Apply_Class_Stmt:
		strings.write_byte(b, '{')
		maybe_string(b, "stmt", "applyClass", true)
		maybe_string(b, "id", s.id)
		maybe_string(b, "styleClass", s.style_class)
		strings.write_byte(b, '}')
	case ^state.Direction_Stmt:
		strings.write_byte(b, '{')
		maybe_string(b, "stmt", "dir", true)
		maybe_string(b, "value", s.value)
		strings.write_byte(b, '}')
	}
}

@(private = "file")
dump_doc :: proc(b: ^strings.Builder, doc: []state.Stmt) {
	strings.write_byte(b, '[')
	for item, i in doc {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		dump_stmt(b, item)
	}
	strings.write_byte(b, ']')
}

// The `dumpModel` of the state generator.
@(private = "file")
dump_state_model :: proc(db: ^state.State_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "direction", state.state_direction(db), true)
	maybe_string(&b, "title", db.title)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	key(&b, "rootDoc")
	dump_doc(&b, db.root_doc[:])
	key(&b, "states")
	strings.write_byte(&b, '[')
	for k, i in db.state_keys {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		strings.write_string(&b, shared.json_quote(k))
		strings.write_byte(&b, ',')
		dump_stmt(&b, db.states[k])
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, ']')
	key(&b, "relations")
	strings.write_byte(&b, '[')
	for r, i in db.relations {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id1", r.id1, true)
		maybe_string(&b, "id2", r.id2)
		maybe_string(&b, "relationTitle", r.relation_title)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "classes")
	strings.write_byte(&b, '[')
	for k, i in db.class_keys {
		c := db.classes[k]
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		strings.write_string(&b, shared.json_quote(k))
		strings.write_byte(&b, ',')
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", c.id, true)
		strings_field(&b, "styles", c.styles[:])
		strings_field(&b, "textStyles", c.text_styles[:])
		strings.write_byte(&b, '}')
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, ']')
	key(&b, "links")
	strings.write_byte(&b, '[')
	for k, i in db.link_keys {
		l := db.links[k]
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		strings.write_string(&b, shared.json_quote(k))
		strings.write_byte(&b, ',')
		strings.write_byte(&b, '{')
		maybe_string(&b, "url", l.url, true)
		maybe_string(&b, "tooltip", l.tooltip)
		strings.write_byte(&b, '}')
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, ']')
	key(&b, "nodes")
	strings.write_byte(&b, '[')
	for n, i in db.graph.nodes {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", n.id, true)
		maybe_string(&b, "shape", n.shape)
		maybe_string(&b, "label", n.label)
		strings_field(&b, "description", n.description)
		maybe_string(&b, "cssClasses", n.css_classes)
		strings_field(&b, "cssCompiledStyles", n.css_compiled_styles)
		strings_field(&b, "cssStyles", n.css_styles)
		maybe_string(&b, "type", n.type)
		maybe_bool(&b, "isGroup", n.is_group)
		maybe_string(&b, "parentId", n.parent_id)
		maybe_string(&b, "dir", n.dir)
		maybe_string(&b, "position", n.position)
		maybe_string(&b, "noteFor", n.note_for)
		maybe_int(&b, "colorIndex", n.color_index)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "edges")
	strings.write_byte(&b, '[')
	for e, i in db.graph.edges {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", e.id, true)
		maybe_string(&b, "start", e.start)
		maybe_string(&b, "end", e.end)
		maybe_string(&b, "label", e.label)
		maybe_string(&b, "classes", e.classes)
		maybe_string(&b, "pattern", e.pattern)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a state diagram, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_state :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_state_model((^state.State_Db)(parsed.model))
}

@(test)
state_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, STATE_MODEL_JSON, dump_state)
}

// A state named many times in one class statement, with a class of many declarations, on many
// lines: the copies of the declarations have a limit, so a short text cannot fill the memory.
@(test)
state_style_copies_are_bounded :: proc(t: ^testing.T) {
	arena: virtual.Arena
	_ = virtual.arena_init_growing(&arena)
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	register_all()
	b := strings.builder_make()
	strings.write_string(&b, "stateDiagram-v2\nclassDef c ")
	strings.write_string(&b, strings.repeat("fill:red,", 999))
	strings.write_string(&b, "fill:red\nclass ")
	strings.write_string(&b, strings.repeat("A,", 999))
	strings.write_string(&b, "A c\n")
	strings.write_string(&b, strings.repeat("A\n", 1000))
	_, err := render_into(strings.to_string(b), {}, context.allocator)
	testing.expect(t, err != nil && err.code == .Limit)
	testing.expect(t, arena.total_used < 512 * 1024 * 1024)
	// A class with a few declarations on a state named a few times is drawn.
	_, fine := render_into("stateDiagram-v2\nclassDef c fill:red,stroke:blue\nclass A,A c\nA\nA --> B\n", {}, context.allocator)
	testing.expect(t, fine == nil)
}

// A `style` statement copies its declarations onto each id of its list: the same limit.
@(test)
state_style_statement_copies_are_bounded :: proc(t: ^testing.T) {
	arena: virtual.Arena
	_ = virtual.arena_init_growing(&arena)
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	register_all()
	source := strings.concatenate({"stateDiagram-v2\nA\nstyle ", strings.repeat("A,", 7999), "A ", strings.repeat("fill:red,", 3499), "fill:red\n"})
	_, err := render_into(source, {}, context.allocator)
	testing.expect(t, err != nil && err.code == .Limit)
	testing.expect(t, arena.total_used < 128 * 1024 * 1024)
	_, fine := render_into("stateDiagram-v2\nA\nstyle A,A fill:red,stroke:blue\n", {}, context.allocator)
	testing.expect(t, fine == nil)
}
