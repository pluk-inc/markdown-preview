// The model of each input of diagrams/wardley/testdata/model.json, compared with the one the
// upstream parses, or the error: the nodes, links, trends, pipelines, annotations, notes, forces,
// axes and size. diagrams/wardley/testdata/make_model.mjs writes the file, and says how to run
// it. No upstream file.
package diagram

import "core:strings"
import "core:testing"
import wardley "diagrams/wardley"
import shared "shared"

@(private = "file")
MODEL_JSON :: #load("diagrams/wardley/testdata/model.json", string)

@(private = "file")
open :: proc(b: ^strings.Builder, name: string, c: byte) {
	key(b, name)
	strings.write_byte(b, c)
}

@(private = "file")
comma :: proc(b: ^strings.Builder, i: int) {
	if i > 0 {
		strings.write_byte(b, ',')
	}
}

@(private = "file")
point :: proc(b: ^strings.Builder, p: wardley.Wardley_Point) {
	strings.write_byte(b, '{')
	maybe_number(b, "x", p.x, true)
	maybe_number(b, "y", p.y)
	strings.write_byte(b, '}')
}

@(private = "file")
forces :: proc(b: ^strings.Builder, name: string, list: []wardley.Wardley_Force) {
	open(b, name, '[')
	for f, i in list {
		comma(b, i)
		strings.write_byte(b, '{')
		maybe_string(b, "name", f.name, true)
		maybe_number(b, "x", f.x)
		maybe_number(b, "y", f.y)
		strings.write_byte(b, '}')
	}
	strings.write_byte(b, ']')
}

// The generator's `dumpModel`.
@(private = "file")
dump_model :: proc(m: ^wardley.Wardley_Model) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", m.title, true)
	maybe_string(&b, "accTitle", m.acc_title)
	maybe_string(&b, "accDescr", m.acc_descr)
	open(&b, "nodes", '[')
	for n, i in m.nodes {
		comma(&b, i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", n.id, true)
		maybe_string(&b, "label", n.label)
		maybe_number(&b, "x", n.x)
		maybe_number(&b, "y", n.y)
		maybe_string(&b, "className", n.class_name)
		maybe_number(&b, "labelOffsetX", n.label_offset_x)
		maybe_number(&b, "labelOffsetY", n.label_offset_y)
		maybe_bool(&b, "inPipeline", n.in_pipeline)
		maybe_bool(&b, "isPipelineParent", n.is_pipeline_parent)
		maybe_bool(&b, "inertia", n.inertia)
		strategy: Maybe(string)
		if s, ok := n.source_strategy.?; ok {
			strategy = wardley.SOURCE_STRATEGY_NAMES[s]
		}
		maybe_string(&b, "sourceStrategy", strategy)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	open(&b, "links", '[')
	for l, i in m.links {
		comma(&b, i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "source", l.source, true)
		maybe_string(&b, "target", l.target)
		maybe_bool(&b, "dashed", l.dashed)
		maybe_string(&b, "label", l.label)
		flow: Maybe(string)
		if f, ok := l.flow.?; ok {
			flow = wardley.FLOW_NAMES[f]
		}
		maybe_string(&b, "flow", flow)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	open(&b, "trends", '[')
	for t, i in m.trends {
		comma(&b, i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "nodeId", t.node_id, true)
		maybe_number(&b, "targetX", t.target_x)
		maybe_number(&b, "targetY", t.target_y)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	open(&b, "pipelines", '[')
	for p, i in m.pipelines {
		comma(&b, i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "nodeId", p.node_id, true)
		open(&b, "componentIds", '[')
		for id, j in p.component_ids {
			comma(&b, j)
			strings.write_string(&b, shared.json_quote(id))
		}
		strings.write_string(&b, "]}")
	}
	strings.write_byte(&b, ']')
	open(&b, "annotations", '[')
	for a, i in m.annotations {
		comma(&b, i)
		strings.write_byte(&b, '{')
		maybe_number(&b, "number", a.number, true)
		open(&b, "coordinates", '[')
		for c, j in a.coordinates {
			comma(&b, j)
			point(&b, c)
		}
		strings.write_byte(&b, ']')
		maybe_string(&b, "text", a.text)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	open(&b, "notes", '[')
	for n, i in m.notes {
		comma(&b, i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "text", n.text, true)
		maybe_number(&b, "x", n.x)
		maybe_number(&b, "y", n.y)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	forces(&b, "accelerators", m.accelerators)
	forces(&b, "deaccelerators", m.deaccelerators)
	key(&b, "annotationsBox")
	if box, ok := m.annotations_box.?; ok {
		point(&b, box)
	} else {
		strings.write_string(&b, "undefined")
	}
	open(&b, "axes", '{')
	maybe_string(&b, "xLabel", m.axes.x_label, true)
	maybe_string(&b, "yLabel", m.axes.y_label)
	key(&b, "stages")
	if stages, ok := m.axes.stages.?; ok {
		strings.write_byte(&b, '[')
		for s, i in stages {
			comma(&b, i)
			strings.write_string(&b, shared.json_quote(s))
		}
		strings.write_byte(&b, ']')
	} else {
		strings.write_string(&b, "undefined")
	}
	key(&b, "stageBoundaries")
	if boundaries, ok := m.axes.stage_boundaries.?; ok {
		strings.write_byte(&b, '[')
		for n, i in boundaries {
			comma(&b, i)
			strings.write_string(&b, shared.dump_value(n))
		}
		strings.write_byte(&b, ']')
	} else {
		strings.write_string(&b, "undefined")
	}
	strings.write_byte(&b, '}')
	key(&b, "size")
	if size, ok := m.size.?; ok {
		strings.write_byte(&b, '{')
		maybe_number(&b, "width", size.width, true)
		maybe_number(&b, "height", size.height)
		strings.write_byte(&b, '}')
	} else {
		strings.write_string(&b, "undefined")
	}
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private = "file")
dump :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^wardley.Wardley_Model)(parsed.model))
}

@(test)
wardley_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, MODEL_JSON, dump)
}
