// The flowchart model of each input of testdata/model.json, compared with the one the upstream
// parses: the nodes, edges, classes, subgraphs and the rest, or the error. testdata/make_model.mjs
// writes the file, and says how to run it. No upstream file.
package diagram_flowchart

import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:strings"
import "core:testing"
import shared "../../shared"

@(private = "file")
MODEL_JSON :: #load("testdata/model.json", string)

@(private = "file")
Model_Case :: struct {
	source: string,
	model:  string,
}

// `JSON.stringify` of a string.
@(private = "file")
quote :: proc(b: ^strings.Builder, s: string) {
	strings.write_byte(b, '"')
	for r in s {
		switch r {
		case '"':
			strings.write_string(b, `\"`)
		case '\\':
			strings.write_string(b, `\\`)
		case '\b':
			strings.write_string(b, `\b`)
		case '\f':
			strings.write_string(b, `\f`)
		case '\n':
			strings.write_string(b, `\n`)
		case '\r':
			strings.write_string(b, `\r`)
		case '\t':
			strings.write_string(b, `\t`)
		case:
			if r < 0x20 {
				fmt.sbprintf(b, `\u%04x`, int(r))
			} else {
				strings.write_rune(b, r)
			}
		}
	}
	strings.write_byte(b, '"')
}

// The `val` of the generator.
@(private = "file")
value :: proc(b: ^strings.Builder, v: shared.Yaml_Value) {
	switch x in v {
	case shared.Yaml_Null:
		strings.write_string(b, "null")
	case bool:
		strings.write_string(b, x ? "true" : "false")
	case f64:
		strings.write_string(b, "n:")
		strings.write_string(b, shared.js_number(x))
	case string:
		quote(b, x)
	case shared.Yaml_Array:
		strings.write_byte(b, '[')
		for item, i in x {
			if i > 0 {
				strings.write_byte(b, ',')
			}
			value(b, item)
		}
		strings.write_byte(b, ']')
	case ^shared.Yaml_Object:
		object(b, x)
	case:
		strings.write_string(b, "undefined")
	}
}

@(private = "file")
object :: proc(b: ^strings.Builder, o: ^shared.Yaml_Object) {
	if o == nil {
		strings.write_string(b, "undefined")
		return
	}
	strings.write_byte(b, '{')
	for entry, i in shared.yaml_entries(o) {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		quote(b, entry.key)
		strings.write_byte(b, ':')
		value(b, entry.value)
	}
	strings.write_byte(b, '}')
}

@(private = "file")
key :: proc(b: ^strings.Builder, name: string, first := false) {
	if !first {
		strings.write_byte(b, ',')
	}
	quote(b, name)
	strings.write_byte(b, ':')
}

@(private = "file")
maybe_string :: proc(b: ^strings.Builder, name: string, v: Maybe(string), first := false) {
	key(b, name, first)
	if s, ok := v.?; ok {
		quote(b, s)
	} else {
		strings.write_string(b, "undefined")
	}
}

@(private = "file")
maybe_number :: proc(b: ^strings.Builder, name: string, v: Maybe(f64)) {
	key(b, name)
	if n, ok := v.?; ok {
		value(b, n)
	} else {
		strings.write_string(b, "undefined")
	}
}

@(private = "file")
strings_field :: proc(b: ^strings.Builder, name: string, list: []string) {
	key(b, name)
	strings.write_byte(b, '[')
	for s, i in list {
		if i > 0 {
			strings.write_byte(b, ',')
		}
		quote(b, s)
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

@(private = "file")
dump_model :: proc(db: ^Flow_Db) -> string {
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
		maybe_string(&b, "labelType", LABEL_TYPE_NAMES[n.label_type])
		maybe_string(&b, "type", n.type)
		strings_field(&b, "styles", n.styles[:])
		strings_field(&b, "classes", n.classes[:])
		maybe_string(&b, "dir", n.dir)
		key(&b, "props")
		object(&b, n.props)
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
		maybe_string(&b, "labelType", LABEL_TYPE_NAMES[e.label_type])
		maybe_string(&b, "stroke", e.stroke)
		length: Maybe(f64)
		if n, ok := e.length.?; ok {
			length = f64(n)
		}
		maybe_number(&b, "length", length)
		dynamic_strings(&b, "style", e.style)
		strings_field(&b, "classes", e.classes[:])
		maybe_string(&b, "id", e.id)
		key(&b, "isUserDefinedId")
		value(&b, e.is_user_defined_id)
		key(&b, "interpolate")
		value(&b, e.interpolate)
		key(&b, "animate")
		value(&b, e.animate)
		key(&b, "animation")
		value(&b, e.animation)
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
		maybe_string(&b, "labelType", LABEL_TYPE_NAMES[s.label_type])
		key(&b, "metadata")
		object(&b, s.metadata)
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
		quote(&b, k)
		strings.write_byte(&b, ',')
		quote(&b, db.tooltips[k])
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, ']')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private = "file")
dump_error :: proc(err: ^shared.Error) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "code", shared.ERROR_CODE_NAMES[err.code], true)
	maybe_string(&b, "message", err.message)
	key(&b, "line")
	value(&b, f64(err.line))
	key(&b, "column")
	value(&b, f64(err.column))
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The upstream core's `inSource`: the edits of the preprocessing, recorded on first use.
@(private = "file")
In_Source :: struct {
	text:   string,
	steps:  [dynamic][]shared.Edit,
	source: string,
	ready:  bool,
}

@(private = "file")
in_source_find :: proc(data: rawptr, at: int) -> (source: string, offset: int) {
	s := (^In_Source)(data)
	if !s.ready {
		s.ready = true
		pre, _ := shared.preprocess(s.text, &s.steps)
		shared.encode_entities(shared.cleanup_comments(pre.with_comments, &s.steps), &s.steps)
		// Match the line break appended for parsing.
		s.source = strings.concatenate({shared.normalize_line_breaks(s.text), "\n"})
	}
	return s.source, shared.input_offset(s.steps[:], at)
}

// What the upstream's `parse` does with the text of a flowchart: the core's `parseSource` and
// `tagErrors`, and the `parse` of the type (index.ts).
@(private = "file")
parse_source :: proc(text: string) -> (db: ^Flow_Db, err: ^shared.Error) {
	if shared.utf16_len(text) > 50000 {
		return nil, shared.new_error("Diagram source is longer than the limit of 50000 characters.", .Limit)
	}
	pre := shared.preprocess(text) or_return
	parsed := strings.concatenate({shared.encode_entities(pre.text), "\n"})
	located := new(In_Source)
	located.text = text
	shared.locating_in({parsed = parsed, find = in_source_find, data = located})

	flow, _ := shared.yaml_record(shared.yaml_get(pre.config, "flowchart") or_else nil)
	inherit, _ := shared.yaml_get(flow, "inheritDir")
	inherit_dir, is_bool := inherit.(bool)
	db = flow_db_make({inherit_dir = is_bool && inherit_dir, max_edges = 5000})
	if title, ok := pre.title.?; ok && title != "" {
		db.title = title
	}
	if err = parse_flowchart(parsed, db); err != nil {
		err.message = shared.written_codes(err.message)
		err.snippet = shared.written_codes(err.snippet)
	}
	return
}

@(test)
model_matches_upstream :: proc(t: ^testing.T) {
	cases: struct {
		cases: []Model_Case,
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
		outer := context.allocator
		context.allocator = virtual.arena_allocator(&arena)
		db, err := parse_source(c.source)
		got := err != nil ? dump_error(err) : dump_model(db)
		if got != c.model {
			failed += 1
			if failed <= 10 {
				testing.expectf(t, false, "input %q\n got  %s\n want %s", c.source, got, c.model)
			}
		}
		context.allocator = outer
		virtual.arena_destroy(&arena)
	}
	testing.expectf(t, failed == 0, "%d of %d models differ", failed, len(cases.cases))
}
