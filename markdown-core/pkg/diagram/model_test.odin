// The flowchart model of each input of diagrams/flowchart/testdata/model.json, compared with the
// one the upstream parses: the nodes, edges, classes, subgraphs and the rest, or the error.
// diagrams/flowchart/testdata/make_model.mjs writes the file, and says how to run it. No
// upstream file.
package diagram

import "core:encoding/json"
import "core:mem/virtual"
import "core:strings"
import "core:testing"
import flowchart "diagrams/flowchart"
import shared "shared"

@(private = "file")
MODEL_JSON :: #load("diagrams/flowchart/testdata/model.json", string)

@(private = "file")
Model_Case :: struct {
	source: string,
	model:  string,
}

@(private = "file")
key :: proc(b: ^strings.Builder, name: string, first := false) {
	if !first {
		strings.write_byte(b, ',')
	}
	strings.write_string(b, shared.json_quote(name))
	strings.write_byte(b, ':')
}

@(private = "file")
value :: proc(b: ^strings.Builder, name: string, v: shared.Yaml_Value, first := false) {
	key(b, name, first)
	strings.write_string(b, shared.dump_value(v))
}

@(private = "file")
maybe_string :: proc(b: ^strings.Builder, name: string, v: Maybe(string), first := false) {
	key(b, name, first)
	if s, ok := v.?; ok {
		strings.write_string(b, shared.json_quote(s))
	} else {
		strings.write_string(b, "undefined")
	}
}

@(private = "file")
maybe_number :: proc(b: ^strings.Builder, name: string, v: Maybe(f64)) {
	key(b, name)
	if n, ok := v.?; ok {
		strings.write_string(b, shared.dump_value(n))
	} else {
		strings.write_string(b, "undefined")
	}
}

@(private = "file")
object :: proc(b: ^strings.Builder, name: string, o: ^shared.Yaml_Object) {
	key(b, name)
	strings.write_string(b, o == nil ? "undefined" : shared.dump_value(o))
}

@(private = "file")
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

@(private = "file")
dynamic_strings :: proc(b: ^strings.Builder, name: string, list: ^[dynamic]string) {
	if list == nil {
		key(b, name)
		strings.write_string(b, "undefined")
	} else {
		strings_field(b, name, list[:])
	}
}

// The `dumpModel` of the generator.
@(private = "file")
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

@(private = "file")
dump_error :: proc(err: ^Error) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "code", shared.ERROR_CODE_NAMES[err.code], true)
	maybe_string(&b, "message", err.message)
	value(&b, "line", f64(err.line))
	value(&b, "column", f64(err.column))
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a flowchart, or the error, as the generator's `dump` writes it.
@(private = "file")
dump :: proc(source: string) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^flowchart.Flow_Db)(parsed.model))
}

@(test)
model_matches_upstream :: proc(t: ^testing.T) {
	register_all()
	cases: struct {
		version: string,
		cases:   []Model_Case,
	}
	// The cases are read into an arena of their own.
	cases_arena: virtual.Arena
	_ = virtual.arena_init_growing(&cases_arena)
	defer virtual.arena_destroy(&cases_arena)
	if json.unmarshal_string(MODEL_JSON, &cases, allocator = virtual.arena_allocator(&cases_arena)) != nil {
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
		got := dump(c.source)
		if got != c.model {
			failed += 1
			if failed <= 10 {
				testing.expectf(t, false, "input %q\n got  %s\n want %s", c.source, got, c.model)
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
