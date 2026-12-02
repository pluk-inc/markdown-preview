// The model of each input of diagrams/agentflow/testdata/model.json, compared with the one the
// upstream parses, or the error: the nodes, edges, flows, classes, mappings and diagnostics,
// the graph that is drawn, and the semantic model. The generator,
// diagrams/agentflow/testdata/make_model.mjs, writes the file and says how to run it. No
// upstream file.
package diagram

import "core:strings"
import "core:testing"
import agentflow "diagrams/agentflow"
import shared "shared"

@(private = "file")
AGENTFLOW_MODEL_JSON :: #load("diagrams/agentflow/testdata/model.json", string)

@(private = "file")
maybe_int :: proc(b: ^strings.Builder, name: string, v: Maybe(int), first := false) {
	key(b, name, first)
	if n, ok := v.?; ok {
		strings.write_string(b, shared.dump_value(f64(n)))
	} else {
		strings.write_string(b, "undefined")
	}
}

// A YAML value; nil is undefined.
@(private = "file")
value :: proc(b: ^strings.Builder, name: string, v: shared.Yaml_Value) {
	key(b, name)
	if v == nil {
		strings.write_string(b, "undefined")
	} else if o, is_object := v.(^shared.Yaml_Object); is_object && o == nil {
		strings.write_string(b, "undefined")
	} else {
		strings.write_string(b, shared.dump_value(v))
	}
}

@(private = "file")
position :: proc(b: ^strings.Builder, name: string, p: ^agentflow.Element_Position) {
	key(b, name)
	if p == nil {
		strings.write_string(b, "undefined")
		return
	}
	strings.write_byte(b, '{')
	maybe_int(b, "startLine", p.start_line, true)
	maybe_int(b, "startColumn", p.start_column)
	maybe_int(b, "endLine", p.end_line)
	maybe_int(b, "endColumn", p.end_column)
	maybe_int(b, "startIndex", p.start_index)
	maybe_int(b, "endIndex", p.end_index)
	strings.write_byte(b, '}')
}

@(private = "file")
open_list :: proc(b: ^strings.Builder, name: string, i: int) {
	if i == 0 {
		key(b, name)
		strings.write_byte(b, '[')
	} else {
		strings.write_byte(b, ',')
	}
}

@(private = "file")
close_list :: proc(b: ^strings.Builder, name: string, n: int) {
	if n == 0 {
		key(b, name)
		strings.write_byte(b, '[')
	}
	strings.write_byte(b, ']')
}

@(private = "file")
semantic_edge :: proc(e: Maybe(agentflow.Edge_Semantic)) -> Maybe(string) {
	if s, ok := e.?; ok {
		return agentflow.EDGE_SEMANTIC_NAMES[s]
	}
	return nil
}

// The `dumpModel` of the generator.
@(private = "file")
dump_model :: proc(db: ^agentflow.Agentflow_Db) -> string {
	graph := agentflow.agent_graph(db, nil)
	semantic := agentflow.semantic_model(db)
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "direction", db.direction, true)
	maybe_string(&b, "title", db.title)
	maybe_string(&b, "accTitle", db.acc_title)
	maybe_string(&b, "accDescr", db.acc_descr)
	for n, i in db.node_list {
		open_list(&b, "nodes", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", n.id, true)
		maybe_string(&b, "text", n.text)
		maybe_string(&b, "labelType", agentflow.LABEL_TYPE_NAMES[n.label_type])
		maybe_string(&b, "type", n.type)
		strings_field(&b, "styles", n.styles[:])
		strings_field(&b, "classes", n.classes[:])
		maybe_string(&b, "dir", n.dir)
		object(&b, "props", n.props)
		maybe_string(&b, "link", n.link)
		maybe_string(&b, "linkTarget", n.link_target)
		object(&b, "metadata", n.metadata)
		key(&b, "isConnector")
		strings.write_string(&b, n.is_connector ? "true" : "undefined")
		strings.write_byte(&b, '}')
	}
	close_list(&b, "nodes", len(db.node_list))
	for e, i in db.edges {
		open_list(&b, "edges", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "start", e.start, true)
		maybe_string(&b, "end", e.end)
		maybe_string(&b, "type", e.type)
		maybe_string(&b, "text", e.text)
		maybe_string(&b, "labelType", agentflow.LABEL_TYPE_NAMES[e.label_type])
		maybe_string(&b, "stroke", e.stroke)
		maybe_string(&b, "edgeSemantic", semantic_edge(e.edge_semantic))
		maybe_int(&b, "length", e.length)
		if e.style == nil {
			key(&b, "style")
			strings.write_string(&b, "undefined")
		} else {
			strings_field(&b, "style", e.style[:])
		}
		strings_field(&b, "classes", e.classes[:])
		maybe_string(&b, "id", e.id)
		maybe_bool(&b, "isUserDefinedId", e.is_user_defined_id)
		value(&b, "interpolate", e.interpolate)
		value(&b, "animate", e.animate)
		value(&b, "animation", e.animation)
		object(&b, "metadata", e.metadata)
		strings.write_byte(&b, '}')
	}
	close_list(&b, "edges", len(db.edges))
	for sg, i in db.subgraphs {
		open_list(&b, "subgraphs", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", sg.id, true)
		strings_field(&b, "nodes", sg.nodes[:])
		maybe_string(&b, "title", sg.title)
		strings_field(&b, "classes", sg.classes[:])
		maybe_string(&b, "dir", sg.dir)
		maybe_string(&b, "labelType", agentflow.LABEL_TYPE_NAMES[sg.label_type])
		maybe_string(&b, "type", sg.type)
		object(&b, "metadata", sg.metadata)
		strings.write_byte(&b, '}')
	}
	close_list(&b, "subgraphs", len(db.subgraphs))
	{
		ids := make([]string, len(db.connector_list))
		for c, i in db.connector_list {
			ids[i] = c.id
		}
		strings_field(&b, "connectors", ids)
	}
	for c, i in db.class_list {
		open_list(&b, "classes", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", c.id, true)
		strings_field(&b, "styles", c.styles[:])
		strings_field(&b, "textStyles", c.text_styles[:])
		strings.write_byte(&b, '}')
	}
	close_list(&b, "classes", len(db.class_list))
	for k, i in db.tooltips.keys {
		open_list(&b, "tooltips", i)
		strings.write_byte(&b, '[')
		strings.write_string(&b, shared.json_quote(k))
		strings.write_byte(&b, ',')
		strings.write_string(&b, shared.json_quote(db.tooltips.values[k]))
		strings.write_byte(&b, ']')
	}
	close_list(&b, "tooltips", len(db.tooltips.keys))
	if db.default_edge_style == nil {
		key(&b, "defaultEdgeStyle")
		strings.write_string(&b, "undefined")
	} else {
		strings_field(&b, "defaultEdgeStyle", db.default_edge_style[:])
	}
	maybe_string(&b, "defaultInterpolate", db.default_interpolate)
	for m, i in db.mappings {
		open_list(&b, "mappings", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", m.id, true)
		maybe_string(&b, "type", agentflow.STATEMENT_TYPE_NAMES[m.type])
		position(&b, "position", &m.position)
		strings.write_byte(&b, '}')
	}
	close_list(&b, "mappings", len(db.mappings))
	for d, i in db.diagnostics {
		open_list(&b, "diagnostics", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", agentflow.DIAGNOSTIC_ID_NAMES[d.id], true)
		maybe_string(&b, "severity", agentflow.SEVERITY_NAMES[d.severity])
		maybe_string(&b, "message", d.message)
		maybe_string(&b, "nodeId", d.node_id)
		maybe_string(&b, "edgeId", d.edge_id)
		position(&b, "position", d.position)
		strings.write_byte(&b, '}')
	}
	close_list(&b, "diagnostics", len(db.diagnostics))
	for n, i in graph.nodes {
		open_list(&b, "graphNodes", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", n.id, true)
		maybe_string(&b, "label", n.label)
		maybe_string(&b, "labelType", agentflow.LABEL_TYPE_NAMES[n.label_type])
		maybe_string(&b, "shape", n.shape)
		maybe_bool(&b, "isGroup", n.is_group)
		maybe_string(&b, "parentId", n.parent_id)
		strings_field(&b, "cssStyles", n.css_styles)
		strings_field(&b, "cssCompiledStyles", n.css_compiled_styles)
		maybe_string(&b, "cssClasses", n.css_classes)
		maybe_string(&b, "dir", n.dir)
		maybe_string(&b, "link", n.link)
		maybe_string(&b, "linkTarget", n.link_target)
		maybe_string(&b, "tooltip", n.tooltip)
		maybe_int(&b, "colorIndex", n.color_index)
		maybe_string(&b, "kind", n.kind)
		object(&b, "metadata", n.metadata)
		strings.write_byte(&b, '}')
	}
	close_list(&b, "graphNodes", len(graph.nodes))
	for e, i in graph.edges {
		open_list(&b, "graphEdges", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", e.id, true)
		maybe_bool(&b, "isUserDefinedId", e.is_user_defined_id)
		maybe_string(&b, "start", e.start)
		maybe_string(&b, "end", e.end)
		maybe_string(&b, "type", e.type)
		maybe_string(&b, "label", e.label)
		maybe_string(&b, "labelType", agentflow.LABEL_TYPE_NAMES[e.label_type])
		maybe_string(&b, "thickness", e.thickness)
		maybe_int(&b, "minlen", e.minlen)
		maybe_string(&b, "arrowTypeEnd", e.arrow_type_end)
		strings_field(&b, "cssCompiledStyles", e.css_compiled_styles)
		strings_field(&b, "style", e.style)
		value(&b, "animate", e.animate)
		value(&b, "animation", e.animation)
		// The port keeps "" for undefined, and for a value that is not a string.
		maybe_string(&b, "curve", e.curve != "" ? Maybe(string)(e.curve) : nil)
		object(&b, "metadata", e.metadata)
		strings.write_byte(&b, '}')
	}
	close_list(&b, "graphEdges", len(graph.edges))
	key(&b, "semantic")
	strings.write_byte(&b, '{')
	maybe_string(&b, "direction", semantic.direction, true)
	for v, i in semantic.vertices {
		open_list(&b, "vertices", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", v.id, true)
		maybe_string(&b, "label", v.label)
		maybe_string(&b, "shape", v.shape)
		kind: Maybe(string)
		if k, ok := v.vertex_kind.?; ok {
			kind = agentflow.VERTEX_KIND_NAMES[k]
		}
		maybe_string(&b, "vertexKind", kind)
		object(&b, "metadata", v.metadata)
		strings.write_byte(&b, '}')
	}
	close_list(&b, "vertices", len(semantic.vertices))
	for e, i in semantic.edges {
		open_list(&b, "edges", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "start", e.start, true)
		maybe_string(&b, "end", e.end)
		maybe_string(&b, "id", e.id)
		maybe_string(&b, "label", e.label)
		maybe_string(&b, "type", e.type)
		maybe_string(&b, "stroke", e.stroke)
		maybe_string(&b, "edgeSemantic", semantic_edge(e.edge_semantic))
		maybe_int(&b, "length", e.length)
		object(&b, "metadata", e.metadata)
		strings.write_byte(&b, '}')
	}
	close_list(&b, "edges", len(semantic.edges))
	for sg, i in semantic.sub_graphs {
		open_list(&b, "subGraphs", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", sg.id, true)
		maybe_string(&b, "type", sg.type)
		maybe_string(&b, "title", sg.title)
		strings_field(&b, "nodes", sg.nodes)
		object(&b, "metadata", sg.metadata)
		maybe_string(&b, "direction", sg.direction)
		strings.write_byte(&b, '}')
	}
	close_list(&b, "subGraphs", len(semantic.sub_graphs))
	for c, i in semantic.connectors {
		open_list(&b, "connectors", i)
		strings.write_byte(&b, '{')
		maybe_string(&b, "id", c.id, true)
		maybe_string(&b, "title", c.title)
		object(&b, "metadata", c.metadata)
		strings.write_byte(&b, '}')
	}
	close_list(&b, "connectors", len(semantic.connectors))
	strings.write_string(&b, "}}")
	return strings.to_string(b)
}

@(private = "file")
dump :: proc(source: string, config: shared.Config) -> string {
	parsed, err := parse_source(source, extra = config)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^agentflow.Agentflow_Db)(parsed.model))
}

@(test)
agentflow_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, AGENTFLOW_MODEL_JSON, dump)
}
