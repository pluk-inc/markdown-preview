// The model of each input of diagrams/<type>/testdata/model.json, compared with the one the
// upstream parses, or the error: for a flowchart the nodes, edges, classes, subgraphs and the
// rest; for a sequence diagram the participants, boxes, messages and notes.
// diagrams/<type>/testdata/make_model.mjs writes the file, and says how to run it. No upstream
// file.
package diagram

import "core:encoding/json"
import "core:mem/virtual"
import "core:strings"
import "core:testing"
import flowchart "diagrams/flowchart"
import sequence "diagrams/sequence"
import shared "shared"

@(private = "file")
MODEL_JSON :: #load("diagrams/flowchart/testdata/model.json", string)

@(private = "file")
SEQUENCE_MODEL_JSON :: #load("diagrams/sequence/testdata/model.json", string)

@(private = "file")
Model_Case :: struct {
	source: string,
	// The config of the options that the upstream test gave with the source, as JSON text, or
	// "" for none.
	config: string,
	model:  string,
	// A model of more than 64 KB: its length, hash and ends (see `big_text`).
	big:    struct {
		length:           f64,
		hash, head, tail: string,
	},
}

@(private)
key :: proc(b: ^strings.Builder, name: string, first := false) {
	if !first {
		strings.write_byte(b, ',')
	}
	strings.write_string(b, shared.json_quote(name))
	strings.write_byte(b, ':')
}

@(private)
value :: proc(b: ^strings.Builder, name: string, v: shared.Yaml_Value, first := false) {
	key(b, name, first)
	strings.write_string(b, shared.dump_value(v))
}

@(private)
maybe_string :: proc(b: ^strings.Builder, name: string, v: Maybe(string), first := false) {
	key(b, name, first)
	if s, ok := v.?; ok {
		strings.write_string(b, shared.json_quote(s))
	} else {
		strings.write_string(b, "undefined")
	}
}

@(private)
maybe_number :: proc(b: ^strings.Builder, name: string, v: Maybe(f64), first := false) {
	key(b, name, first)
	if n, ok := v.?; ok {
		strings.write_string(b, shared.dump_value(n))
	} else {
		strings.write_string(b, "undefined")
	}
}

// The fields of a model as the model scripts write them (`rec`, `val`): package-private, for the
// model test of each type.
@(private)
text :: proc(b: ^strings.Builder, name: string, v: string, first := false) {
	key(b, name, first)
	strings.write_string(b, shared.json_quote(v))
}

@(private)
number :: proc(b: ^strings.Builder, name: string, v: f64, first := false) {
	key(b, name, first)
	strings.write_string(b, shared.dump_value(v))
}

@(private)
boolean :: proc(b: ^strings.Builder, name: string, v: bool, first := false) {
	key(b, name, first)
	strings.write_string(b, v ? "true" : "false")
}

@(private)
object :: proc(b: ^strings.Builder, name: string, o: ^shared.Yaml_Object) {
	key(b, name)
	strings.write_string(b, o == nil ? "undefined" : shared.dump_value(o))
}

@(private)
strings_field :: proc(b: ^strings.Builder, name: string, list: []string) {
	key(b, name)
	strings.write_byte(b, '[')
	for s, i in list {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		strings.write_string(b, shared.json_quote(s))
	}
	strings.write_byte(b, ']')
}

@(private)
dynamic_strings :: proc(b: ^strings.Builder, name: string, list: ^[dynamic]string) {
	if list == nil {
		key(b, name)
		strings.write_string(b, "undefined")
	} else {
		strings_field(b, name, list[:])
	}
}

// The `dumpModel` of the generator.
@(private)
dump_model :: proc(db: ^flowchart.Flow_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "direction", db.direction, true)
	maybe_string(&b, "title", db.title)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	dynamic_strings(&b, "defaultEdgeStyle", db.default_edge_style)
	maybe_string(&b, "defaultInterpolate", db.default_interpolate)
	key(&b, "nodes")
	strings.write_byte(&b, '[')
	for n, i in db.node_list {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", n.id, true)
		maybe_string(&b, "text", n.text)
		maybe_string(&b, "labelType", flowchart.LABEL_TYPE_NAMES[n.label_type])
		maybe_string(&b, "type", n.type)
		strings_field(&b, "styles", n.styles[:])
		strings_field(&b, "classes", n.classes[:])
		maybe_string(&b, "dir", n.dir)
		object(&b, "props", n.props)
		maybe_string(&b, "link", n.link)
		maybe_string(&b, "linkTarget", n.link_target)
		maybe_string(&b, "icon", n.icon)
		maybe_string(&b, "form", n.form)
		maybe_string(&b, "pos", n.pos)
		maybe_string(&b, "img", n.img)
		maybe_string(&b, "constraint", n.constraint)
		maybe_number(&b, "assetWidth", n.asset_width)
		maybe_number(&b, "assetHeight", n.asset_height)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "edges")
	strings.write_byte(&b, '[')
	for e, i in db.edges {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "start", e.start, true)
		maybe_string(&b, "end", e.end)
		maybe_string(&b, "type", e.type)
		maybe_string(&b, "text", e.text)
		maybe_string(&b, "labelType", flowchart.LABEL_TYPE_NAMES[e.label_type])
		maybe_string(&b, "stroke", e.stroke)
		length: Maybe(f64)
		if n, ok := e.length.?; ok {
			length = f64(n)
		}
		maybe_number(&b, "length", length)
		dynamic_strings(&b, "style", e.style)
		strings_field(&b, "classes", e.classes[:])
		maybe_string(&b, "id", e.id)
		value(&b, "isUserDefinedId", e.is_user_defined_id)
		value(&b, "interpolate", e.interpolate)
		value(&b, "animate", e.animate)
		value(&b, "animation", e.animation)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "classes")
	strings.write_byte(&b, '[')
	for c, i in db.class_list {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", c.id, true)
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
		maybe_string(&b, "id", s.id, true)
		strings_field(&b, "nodes", s.nodes[:])
		maybe_string(&b, "title", s.title)
		strings_field(&b, "classes", s.classes[:])
		maybe_string(&b, "dir", s.dir)
		maybe_string(&b, "labelType", flowchart.LABEL_TYPE_NAMES[s.label_type])
		object(&b, "metadata", s.metadata)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "tooltips")
	strings.write_byte(&b, '[')
	for k, i in db.tooltip_keys {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		strings.write_string(&b, shared.json_quote(k))
		strings.write_byte(&b, ',')
		strings.write_string(&b, shared.json_quote(db.tooltips[k]))
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private)
dump_error :: proc(err: ^Error) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "code", code_name(err.code), true)
	maybe_string(&b, "message", err.message)
	value(&b, "line", f64(err.line))
	value(&b, "column", f64(err.column))
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a flowchart, or the error, as the generator's `dump` writes it.
@(private = "file")
dump :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^flowchart.Flow_Db)(parsed.model))
}

@(test)
model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, MODEL_JSON, dump)
}

// The model of a sequence diagram, or the error, as its generator's `dump` writes it.
@(private = "file")
dump_sequence :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_sequence_model((^sequence.Seq_Db)(parsed.model))
}

@(test)
sequence_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, SEQUENCE_MODEL_JSON, dump_sequence)
}

// A `Map` of a sequence diagram as its generator writes it: a list of its entries, in order.
@(private = "file")
seq_entries :: proc(b: ^strings.Builder, name: string, keys: []string, values: map[string]shared.Yaml_Value) {
	key(b, name)
	strings.write_byte(b, '[')
	for k, i in keys {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		strings.write_byte(b, '[')
		strings.write_string(b, shared.json_quote(k))
		strings.write_byte(b, ',')
		strings.write_string(b, shared.dump_value(values[k]))
		strings.write_byte(b, ']')
	}
	strings.write_byte(b, ']')
}

@(private = "file")
seq_counts :: proc(b: ^strings.Builder, name: string, keys: []string, values: map[string]int) {
	key(b, name)
	strings.write_byte(b, '[')
	for k, i in keys {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		strings.write_byte(b, '[')
		strings.write_string(b, shared.json_quote(k))
		strings.write_byte(b, ',')
		strings.write_string(b, shared.dump_value(f64(values[k])))
		strings.write_byte(b, ']')
	}
	strings.write_byte(b, ']')
}

@(private)
maybe_bool :: proc(b: ^strings.Builder, name: string, v: Maybe(bool), first := false) {
	key(b, name, first)
	if x, ok := v.?; ok {
		strings.write_string(b, x ? "true" : "false")
	} else {
		strings.write_string(b, "undefined")
	}
}

// The `dumpModel` of the sequence generator.
@(private = "file")
dump_sequence_model :: proc(db: ^sequence.Seq_Db) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", db.title, true)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	key(&b, "actors")
	strings.write_byte(&b, '[')
	for id, i in db.actor_keys {
		a := db.actors[id]
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", id, true)
		box: Maybe(f64)
		for x, k in db.boxes {
			if x == a.box {
				box = f64(k)
				break
			}
		}
		if a.box != nil && box == nil {
			box = -1
		}
		maybe_number(&b, "box", box)
		maybe_string(&b, "name", a.name)
		maybe_string(&b, "description", a.description)
		maybe_bool(&b, "wrap", a.wrap)
		maybe_string(&b, "prevActor", a.prev_actor)
		maybe_string(&b, "nextActor", a.next_actor)
		maybe_string(&b, "details", a.details)
		maybe_string(&b, "type", a.type)
		seq_entries(&b, "links", a.links.keys[:], a.links.values)
		seq_entries(&b, "properties", a.properties.keys[:], a.properties.values)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	seq_counts(&b, "createdActors", db.created_keys[:], db.created_actors)
	seq_counts(&b, "destroyedActors", db.destroyed_keys[:], db.destroyed_actors)
	key(&b, "boxes")
	strings.write_byte(&b, '[')
	for x, i in db.boxes {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "name", x.name, true)
		maybe_bool(&b, "wrap", x.wrap)
		maybe_string(&b, "fill", x.fill)
		strings_field(&b, "actorKeys", x.actor_keys[:])
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "messages")
	strings.write_byte(&b, '[')
	for m, i in db.messages {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", m.id, true)
		maybe_string(&b, "from", m.from)
		maybe_string(&b, "to", m.to)
		switch v in m.message {
		case string:
			maybe_string(&b, "message", v)
		case sequence.Seq_Numbering:
			key(&b, "message")
			strings.write_byte(&b, '{')
			maybe_number(&b, "start", v.start, true)
			maybe_number(&b, "step", v.step)
			maybe_bool(&b, "visible", v.visible)
			strings.write_byte(&b, '}')
		}
		maybe_bool(&b, "wrap", m.wrap)
		type: Maybe(f64)
		if x, ok := m.type.?; ok {
			type = f64(x)
		}
		maybe_number(&b, "type", type)
		maybe_bool(&b, "activate", m.activate)
		placement: Maybe(f64)
		if x, ok := m.placement.?; ok {
			placement = f64(x)
		}
		maybe_number(&b, "placement", placement)
		central: Maybe(f64)
		if x, ok := m.central_connection.?; ok {
			central = f64(x)
		}
		maybe_number(&b, "centralConnection", central)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "notes")
	strings.write_byte(&b, '[')
	for n, i in db.notes {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		switch a in n.actor {
		case string:
			maybe_string(&b, "actor", a, true)
		case [2]string:
			pair := a
			key(&b, "actor", true)
			strings.write_byte(&b, '[')
			strings.write_string(&b, shared.json_quote(pair[0]))
			strings.write_byte(&b, ',')
			strings.write_string(&b, shared.json_quote(pair[1]))
			strings.write_byte(&b, ']')
		}
		maybe_number(&b, "placement", f64(n.placement))
		maybe_string(&b, "message", n.message)
		maybe_bool(&b, "wrap", n.wrap)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// Each input of a model file, with the model of the port (or its error) beside the upstream's,
// for the model test of each type (a file of its own in this package): `dump` gets the config
// that the upstream's test gave with the source, nil for none.
models_match :: proc(t: ^testing.T, file: string, dump: proc(source: string, config: shared.Config) -> string) {
	register_all()
	cases: struct {
		version: string,
		cases:   []Model_Case,
	}
	// The cases are read into an arena of their own.
	cases_arena: virtual.Arena
	_ = virtual.arena_init_growing(&cases_arena)
	defer virtual.arena_destroy(&cases_arena)
	if json.unmarshal_string(file, &cases, allocator = virtual.arena_allocator(&cases_arena)) != nil {
		testing.fail_now(t, "testdata/model.json does not parse")
	}
	testing.expect(t, len(cases.cases) > 0, "testdata/model.json has no cases")
	failed := 0
	for c in cases.cases {
		// One arena for each input, as a render has.
		arena: virtual.Arena
		_ = virtual.arena_init_growing(&arena)
		defer virtual.arena_destroy(&arena)
		context.allocator = virtual.arena_allocator(&arena)
		config: shared.Config
		if c.config != "" {
			value, parse_err := json.parse_string(c.config)
			testing.expectf(t, parse_err == nil, "the config %q does not parse", c.config)
			config = yaml_of_json(value).(^shared.Yaml_Object)
		}
		got := dump(c.source, config)
		want := c.big.hash != "" ? big_text(got, c.big.length, c.big.hash, c.big.head, c.big.tail) : c.model
		if got != want {
			failed += 1
			if failed <= 10 {
				testing.expectf(t, false, "input %q\n got  %s\n want %s", c.source, got, want)
			}
		}
	}
	testing.expectf(t, failed == 0, "%d of %d models differ", failed, len(cases.cases))
}

// The generator leaves out inputs over the limit of 50,000 characters (UTF-16 units), which
// would only make the file large: here, one at the limit parses, and one over it does not.
@(test)
model_source_limit :: proc(t: ^testing.T) {
	register_all()
	arena: virtual.Arena
	_ = virtual.arena_init_growing(&arena)
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	head := "graph TD\nA["
	// "é" is one unit and two bytes, "😀" two of each: the limit counts units, not bytes.
	fill := strings.repeat("é😀", (DEFAULT_LIMIT - len(head) - 1) / 3)
	at_limit := strings.concatenate({head, fill, strings.repeat("x", DEFAULT_LIMIT - len(head) - 1 - shared.utf16_len(fill)), "]"})
	testing.expect_value(t, shared.utf16_len(at_limit), DEFAULT_LIMIT)
	_, err := parse_source(at_limit)
	testing.expect(t, err == nil)
	_, err = parse_source(strings.concatenate({at_limit, " "}))
	testing.expect(t, err != nil && err.code == .Limit)
	if err != nil {
		testing.expect_value(t, err.message, "Diagram source is longer than the limit of 50000 characters.")
	}
}
