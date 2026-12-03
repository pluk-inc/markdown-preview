// Port of src/diagrams/agentflow/db.ts.
package diagram_agentflow

import "core:math"
import "core:strings"
import layout "../../layout"
import shared "../../shared"
import common "../common"

Agentflow_Db_Options :: struct {
	max_edges:   Maybe(f64),
	inherit_dir: Maybe(bool),
	direction:   Maybe(string),
	// Lines of front matter before the text the parser sees, added to every reported line.
	line_offset: Maybe(int),
	// The text the parser sees, where errors are located.
	source:      Maybe(string),
}

// Presentation-only metadata keys, left out of the semantic model.
@(private = "file")
PRESENTATION_KEYS := [?]string{"shape", "view", "icon", "img", "form", "pos", "w", "h", "class", "style", "labelType"}

@(private = "file")
TOOL_SHAPES := [?]string{"subroutine", "subprocess", "subproc", "framed-rectangle", "tool"}

is_tool_definition :: proc(vertex: ^Agent_Node) -> bool {
	type, ok := vertex.type.?
	if !ok {
		return false
	}
	for s in TOOL_SHAPES {
		if s == type {
			return true
		}
	}
	return false
}

// `strings.concatenate` of its arguments.
concat :: proc(parts: ..string) -> string {
	return strings.concatenate(parts)
}

@(private = "file")
label_type :: proc(type: shared.Yaml_Value) -> Label_Type {
	if s, ok := type.(string); ok {
		switch s {
		case "markdown":
			return .Markdown
		case "string":
			return .String
		case "text":
			return .Text
		}
	}
	return .Markdown
}

@(private = "file")
unquote :: proc(text: string) -> string {
	if !strings.has_prefix(text, "\"") || !strings.has_suffix(text, "\"") {
		return text
	}
	// A lone `"` is both: `substring(1, 0)` swaps its ends, and gives the `"`.
	return len(text) == 1 ? text : text[1:len(text) - 1]
}

@(private = "file")
is_object :: proc(value: shared.Yaml_Value) -> (^shared.Yaml_Object, bool) {
	return shared.yaml_record(value)
}

// Drops `__proto__`, `constructor` and `prototype` keys at every level, so that a consumer
// merging metadata into its own objects cannot be made to pollute a prototype.
@(private = "file")
strip_prototype_keys :: proc(root: shared.Yaml_Value) -> shared.Yaml_Value {
	// The copy is made with no recursion: each nested value is a pending pair, as upstream.
	// `to` is the copy by value, not the address of the place that holds it: an object moves
	// its entries when it grows. An array and an object are filled through the value.
	Pending :: struct {
		from: shared.Yaml_Value,
		to:   shared.Yaml_Value,
	}
	copy :: proc(value: shared.Yaml_Value) -> shared.Yaml_Value {
		#partial switch v in value {
		case shared.Yaml_Array:
			return shared.Yaml_Array(make([]shared.Yaml_Value, len(v)))
		case ^shared.Yaml_Object:
			if v != nil {
				return shared.yaml_object_make()
			}
		}
		return value
	}
	out := copy(root)
	pending := make([dynamic]Pending)
	append(&pending, Pending{root, out})
	for len(pending) > 0 {
		p := pop(&pending)
		#partial switch from in p.from {
		case shared.Yaml_Array:
			to := p.to.(shared.Yaml_Array)
			for entry, i in from {
				to[i] = copy(entry)
				#partial switch _ in entry {
				case shared.Yaml_Array, ^shared.Yaml_Object:
					append(&pending, Pending{entry, to[i]})
				}
			}
		case ^shared.Yaml_Object:
			if from == nil {
				continue
			}
			to := p.to.(^shared.Yaml_Object)
			for entry in shared.yaml_entries(from) {
				key := entry.key
				if key == "__proto__" || key == "constructor" || key == "prototype" {
					continue
				}
				next := copy(entry.value)
				shared.yaml_set(to, key, next)
				#partial switch _ in entry.value {
				case shared.Yaml_Array, ^shared.Yaml_Object:
					append(&pending, Pending{entry.value, next})
				}
			}
		}
	}
	return out
}

// Adds what a metadata block holds to an element's metadata. Mermaid spreads the parsed YAML
// whatever it is, so a list adds its indexes as keys and a string its characters.
@(private = "file")
merge :: proc(into: Metadata, doc: shared.Yaml_Value) -> Metadata {
	into := into
	if into == nil {
		into = shared.yaml_object_make()
	}
	#partial switch v in doc {
	case ^shared.Yaml_Object:
		for entry in shared.yaml_entries(v) {
			shared.yaml_set(into, entry.key, entry.value)
		}
	case shared.Yaml_Array:
		for item, i in v {
			shared.yaml_set(into, shared.js_int(i), item)
		}
	case string:
		// Each UTF-16 unit is a character of a string.
		units := shared.utf16_units(v)
		for i in 0 ..< len(units) {
			shared.yaml_set(into, shared.js_int(i), shared.utf16_text(units[i:i + 1]))
		}
	}
	return into
}

// const RE_BLOCK_SCALAR = /:\s*[>|][\d+-]*\s*$/;
@(private = "file")
RE_BLOCK_SCALAR :: proc(code: string) -> bool {
	for at := strings.index_byte(code, ':'); at >= 0; {
		j := shared.skip_spaces(code, at + 1)
		if j < len(code) && (code[j] == '>' || code[j] == '|') {
			j += 1
			for j < len(code) && ((code[j] >= '0' && code[j] <= '9') || code[j] == '+' || code[j] == '-') {
				j += 1
			}
			if shared.skip_spaces(code, j) == len(code) {
				return true
			}
		}
		next := strings.index_byte(code[at + 1:], ':')
		at = next < 0 ? -1 : at + 1 + next
	}
	return false
}

// `code.replace(/,([\t ]*)$/, '$1')`.
@(private = "file")
drop_trailing_comma :: proc(code: string) -> string {
	end := len(code)
	for end > 0 && (code[end - 1] == ' ' || code[end - 1] == '\t') {
		end -= 1
	}
	if end > 0 && code[end - 1] == ',' {
		return concat(code[:end - 1], code[end:])
	}
	return code
}

// The indentation of a line, as `line.length - line.trimStart().length` counts it: UTF-16 units.
@(private = "file")
indent_of :: proc(line: string) -> int {
	return shared.utf16_len(line) - shared.utf16_len(shared.js_trim_start(line))
}

// Removes the comma that ends a line of a multi-line metadata body, which block YAML does not allow.
// Commas inside quoted scalars, flow collections and block scalars are content and stay.
@(private = "file")
strip_line_trailing_commas :: proc(body: string) -> string {
	in_single := false
	in_double := false
	flow_depth := 0
	block_scalar_indent: Maybe(int)
	out := make([dynamic]string)
	for line in strings.split(body, "\n") {
		if indent, ok := block_scalar_indent.?; ok {
			if shared.js_trim(line) == "" || indent_of(line) > indent {
				append(&out, line)
				continue
			}
			block_scalar_indent = nil
		}
		comment_start := -1
		for i := 0; i < len(line); i += 1 {
			ch := line[i]
			if in_double {
				if ch == '\\' {
					i += 1
				} else if ch == '"' {
					in_double = false
				}
			} else if in_single {
				if ch == '\'' {
					in_single = false
				}
			} else if ch == '"' {
				in_double = true
			} else if ch == '\'' {
				in_single = true
			} else if ch == '#' && (i == 0 || line[i - 1] == ' ' || line[i - 1] == '\t') {
				comment_start = i
				break
			} else if ch == '[' || ch == '{' {
				flow_depth += 1
			} else if ch == ']' || ch == '}' {
				flow_depth = max(0, flow_depth - 1)
			}
		}
		if in_single || in_double || flow_depth > 0 {
			append(&out, line)
			continue
		}
		code := comment_start >= 0 ? line[:comment_start] : line
		comment := comment_start >= 0 ? line[comment_start:] : ""
		if RE_BLOCK_SCALAR(code) {
			block_scalar_indent = indent_of(line)
			append(&out, line)
			continue
		}
		append(&out, concat(drop_trailing_comma(code), comment))
	}
	return strings.join(out[:], "\n")
}

@(private = "file")
edge_semantic :: proc(type: string, stroke: string) -> Maybe(Edge_Semantic) {
	if type == "arrow_point" && stroke == "normal" {
		return .Sequence
	}
	if type == "arrow_cross" && stroke == "normal" {
		return .Failure
	}
	if type == "arrow_open" && stroke == "dotted" {
		return .Reference
	}
	return nil
}

// A link is ASCII once its blanks are trimmed, so bytes are its characters.
@(private = "file")
destruct_end_link :: proc(raw: string) -> Link_Info {
	str := shared.js_trim(raw)
	line := str[:max(len(str) - 1, 0)]
	type := "arrow_open"
	switch str[len(line):] {
	case "x":
		type = "arrow_cross"
	case ">":
		type = "arrow_point"
	case "-", ".":
		line = str
	}
	stroke := "normal"
	length := len(line) - 1
	dots := 0
	for i in 0 ..< len(line) {
		if line[i] == '.' {
			dots += 1
		}
	}
	if dots > 0 {
		stroke = "dotted"
		length = dots
	}
	return {type = type, stroke = stroke, length = length}
}

@(private = "file")
semantic_metadata :: proc(metadata: Metadata) -> Metadata {
	if metadata == nil {
		return nil
	}
	out := shared.yaml_object_make()
	any := false
	keys: for entry in shared.yaml_entries(metadata) {
		for key in PRESENTATION_KEYS {
			if key == entry.key {
				continue keys
			}
		}
		shared.yaml_set(out, entry.key, entry.value)
		any = true
	}
	return any ? out : nil
}

// The upstream's class. The model's fields come first (`using`), and then the ones the class
// keeps to itself.
Agentflow_Db :: struct {
	using model:      Agentflow_Model,
	line_offset:      int,
	subgraph_lookup:  map[string]^Agent_Subgraph,
	global_nodes:     map[string]struct{},
	members:          map[string]struct{},
	edge_by_id:       map[string]^Agent_Edge,
	pair_count:       map[string]int,
	sub_count:        int,
	bare_mappings:    map[^Element_Mapping]struct{},
	first_mapping:    map[string]^Element_Mapping,
	reported:         map[string][dynamic]^Diagnostic,
	options:          Agentflow_Db_Options,
	// The upstream keeps the graph of a model in a `WeakMap`: the port keeps it here.
	graph:            Maybe(Agent_Graph),
}

agentflow_db_make :: proc(options: Agentflow_Db_Options = {}) -> ^Agentflow_Db {
	db := new(Agentflow_Db)
	db.options = options
	db.line_offset = options.line_offset.? or_else 0
	db.nodes = make(map[string]^Agent_Node)
	db.node_list = make([dynamic]^Agent_Node)
	db.edges = make([dynamic]^Agent_Edge)
	db.subgraphs = make([dynamic]^Agent_Subgraph)
	db.connectors = make(map[string]^Agent_Node)
	db.connector_list = make([dynamic]^Agent_Node)
	db.classes = make(map[string]^Agent_Class_Def)
	db.class_list = make([dynamic]^Agent_Class_Def)
	db.mappings = make([dynamic]^Element_Mapping)
	db.diagnostics = make([dynamic]^Diagnostic)
	db.subgraph_lookup = make(map[string]^Agent_Subgraph)
	db.global_nodes = make(map[string]struct{})
	db.members = make(map[string]struct{})
	db.edge_by_id = make(map[string]^Agent_Edge)
	db.pair_count = make(map[string]int)
	db.bare_mappings = make(map[^Element_Mapping]struct{})
	db.first_mapping = make(map[string]^Element_Mapping)
	db.reported = make(map[string][dynamic]^Diagnostic)
	return db
}

@(private = "file")
metadata :: proc(db: ^Agentflow_Db, id: string, source: string, loc: Maybe(Loc)) -> (value: shared.Yaml_Value, err: ^shared.Error) {
	multiline := strings.contains_rune(source, '\n')
	parsed, failure := shared.parse_yaml(multiline ? concat(source, "\n") : concat("{\n", source, "\n}"))
	if failure != nil {
		// Block YAML rejects the comma-separated style of the single-line form, so try once more without the commas.
		stripped := multiline ? strip_line_trailing_commas(source) : source
		retried: shared.Yaml_Value
		ok := false
		if stripped != source {
			again, again_failure := shared.parse_yaml(concat(stripped, "\n"))
			if again_failure == nil {
				retried = again
				ok = true
			}
		}
		if !ok {
			line, column := error_at(db, loc)
			at := ""
			if _, has := loc.?; has {
				at = concat(" (", shared.js_int(line), ":", shared.js_int(column), ")")
			}
			return nil, shared.new_error(
				concat("Metadata of \"", id, "\" is not valid YAML. ", failure.message, at),
				.Syntax,
				{type = "agentflow", line = line, column = column},
			)
		}
		parsed = retried
	}
	// `parsed ?? {}`
	if parsed == nil {
		return shared.yaml_object_make(), nil
	}
	if _, is_null := parsed.(shared.Yaml_Null); is_null {
		return shared.yaml_object_make(), nil
	}
	return strip_prototype_keys(parsed), nil
}

@(private = "file")
error_at :: proc(db: ^Agentflow_Db, loc: Maybe(Loc)) -> (line: int, column: int) {
	l, has := loc.?
	if !has {
		return 0, 0
	}
	source, has_source := db.options.source.?
	if !has_source {
		return l.first_line + db.line_offset, l.first_column + 1
	}
	start := 0
	for line := 1; line < l.first_line; line += 1 {
		next := shared.index_from(source, "\n", start)
		start = next == -1 ? 0 : next + 1
	}
	at := shared.locate(source, shared.utf16_index(source, start) + l.first_column)
	return at.line, at.column
}

@(private = "file")
shape_error :: proc(db: ^Agentflow_Db, message: string, loc: Maybe(Loc)) -> ^shared.Error {
	line, column := error_at(db, loc)
	return shared.new_error(message, .Semantic, {type = "agentflow", line = line, column = column})
}

// `JSON.stringify` of a value read from YAML.
@(private = "file")
json_stringify :: proc(value: shared.Yaml_Value) -> string {
	switch v in value {
	case shared.Yaml_Null:
		return "null"
	case bool:
		return v ? "true" : "false"
	case f64:
		return !layout.is_finite(v) ? "null" : shared.js_number(v)
	case string:
		return shared.json_quote(v)
	case shared.Yaml_Array:
		b := strings.builder_make()
		strings.write_byte(&b, '[')
		for item, i in v {
			if i > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_string(&b, item == nil ? "null" : json_stringify(item))
		}
		strings.write_byte(&b, ']')
		return strings.to_string(b)
	case ^shared.Yaml_Object:
		b := strings.builder_make()
		strings.write_byte(&b, '{')
		first := true
		for e in shared.yaml_entries(v) {
			if e.value == nil {
				continue
			}
			if !first {
				strings.write_byte(&b, ',')
			}
			first = false
			strings.write_string(&b, shared.json_quote(e.key))
			strings.write_byte(&b, ':')
			strings.write_string(&b, json_stringify(e.value))
		}
		strings.write_byte(&b, '}')
		return strings.to_string(b)
	}
	return "undefined"
}

add_vertex :: proc(
	db: ^Agentflow_Db,
	id: string,
	text_obj: Maybe(Flow_Text) = nil,
	type: Maybe(string) = nil,
	style: Maybe([]string) = nil,
	classes: Maybe([]string) = nil,
	dir: Maybe(string) = nil,
	props: ^shared.Yaml_Object = nil,
	metadata_text: Maybe(string) = nil,
	metadata_loc: Maybe(Loc) = nil,
) -> ^shared.Error {
	if id == "" || shared.js_trim(id) == "" {
		return nil
	}
	// The upstream's default `props = {}`.
	props := props
	if props == nil {
		props = shared.yaml_object_make()
	}

	doc: shared.Yaml_Value
	fields: ^shared.Yaml_Object
	authored_shape: Maybe(string)
	if source, has := metadata_text.?; has {
		doc = metadata(db, id, source, metadata_loc) or_return
		if object, ok := is_object(doc); ok {
			fields = object
			if shape, is_string := shared.yaml_get(object, "shape"); is_string {
				if s, ok := shape.(string); ok {
					authored_shape = s
					shared.yaml_set(object, "shape", resolve_shape_alias(s).?)
				}
			}
		}
	}
	has_doc := shared.yaml_truthy(doc)

	if subgraph := db.subgraph_lookup[id]; subgraph != nil && has_doc {
		subgraph.metadata = merge(subgraph.metadata, doc)
		return nil
	}

	if connector := db.connectors[id]; connector != nil && has_doc {
		connector.metadata = merge(connector.metadata, doc)
		return nil
	}

	// Mermaid reserves this id and creates no node for it.
	if id == "connectors" {
		return nil
	}

	if edge := db.edge_by_id[id]; edge != nil {
		if value, ok := shared.yaml_get(fields, "animate"); ok {
			edge.animate = value
		}
		if value, ok := shared.yaml_get(fields, "animation"); ok {
			edge.animation = value
		}
		if value, ok := shared.yaml_get(fields, "curve"); ok {
			edge.interpolate = value
		}
		if has_doc {
			edge.metadata = merge(edge.metadata, doc)
		}
		return nil
	}

	vertex := db.nodes[id]
	if vertex == nil {
		vertex = new(Agent_Node)
		vertex^ = {
			id         = id,
			label_type = .Text,
			styles     = make([dynamic]string),
			classes    = make([dynamic]string),
		}
		db.nodes[id] = vertex
		append(&db.node_list, vertex)
	}

	if text_obj, has := text_obj.?; has {
		vertex.label_type = text_obj.type
		vertex.text = unquote(shared.js_trim(text_obj.text))
	} else if vertex.text == nil {
		vertex.text = id
	}
	if type, has := type.?; has {
		vertex.type = type
	}
	if style, has := style.?; has {
		append(&vertex.styles, ..style)
	}
	if classes, has := classes.?; has {
		append(&vertex.classes, ..classes)
	}
	if dir, has := dir.?; has {
		vertex.dir = dir
	}
	if vertex.props == nil {
		vertex.props = props
	} else {
		for entry in shared.yaml_entries(props) {
			shared.yaml_set(vertex.props, entry.key, entry.value)
		}
	}

	if !has_doc {
		return nil
	}
	vertex.metadata = merge(vertex.metadata, doc)
	if fields == nil {
		return nil
	}

	if shape_value, _ := shared.yaml_get(fields, "shape"); shared.yaml_truthy(shape_value) {
		authored, is_string := authored_shape.?
		if !is_string {
			return shape_error(db, concat("No such shape: ", json_stringify(shape_value), "."), metadata_loc)
		}
		if authored != shared.js_lower(authored) || strings.contains_rune(authored, '_') {
			return shape_error(db, concat("No such shape: ", authored, ". Shape names should be lowercase."), metadata_loc)
		}
		shape := shape_value.(string)
		if !is_valid_shape(shape) {
			return shape_error(db, concat("No such shape: ", shape, "."), metadata_loc)
		}
		vertex.type = shape
	}
	if label, _ := shared.yaml_get(fields, "label"); shared.yaml_truthy(label) {
		vertex.text = shared.yaml_to_string(label) or_return
		type_value, _ := shared.yaml_get(fields, "labelType")
		vertex.label_type = label_type(type_value)
	}
	return nil
}

add_single_link :: proc(db: ^Agentflow_Db, start: string, end: string, type: Maybe(Link_Info), id: Maybe(string) = nil) -> ^shared.Error {
	edge := new(Agent_Edge)
	edge^ = {
		start              = start,
		end                = end,
		type               = nil,
		text               = "",
		label_type         = .Text,
		classes            = make([dynamic]string),
		is_user_defined_id = false,
	}
	if interpolate, has := db.default_interpolate.?; has {
		edge.interpolate = interpolate
	}
	if info, has_info := type.?; has_info {
		if link_text, has := info.text.?; has {
			edge.text = unquote(shared.js_trim(link_text.text))
			edge.label_type = link_text.type
		}
		edge.type = info.type
		edge.stroke = info.stroke
		// `type.length! > 10 ? 10 : type.length`
		edge.length = info.length
		if length, has := info.length.?; has && length > 10 {
			edge.length = 10
		}
		if semantic, has := info.edge_semantic.?; has {
			edge.edge_semantic = semantic
		}
	}
	pair := concat(start, "\x00", end)
	existing := db.pair_count[pair] or_else 0
	if id, has := id.?; has && id != "" && !(id in db.edge_by_id) {
		edge.id = id
		edge.is_user_defined_id = true
	} else {
		edge.id = concat("L_", start, "_", end, "_", shared.js_int(existing == 0 ? 0 : existing + 1))
	}

	if max, has := db.options.max_edges.?; has && f64(len(db.edges)) >= max {
		return shared.new_error(concat("Edge limit exceeded. The limit is ", shared.js_number(max), "."), .Limit, {type = "agentflow"})
	}
	append(&db.edges, edge)
	db.pair_count[pair] = existing + 1
	edge_id := edge.id.?
	if !(edge_id in db.edge_by_id) {
		db.edge_by_id[edge_id] = edge
	}
	return nil
}

add_link :: proc(db: ^Agentflow_Db, starts: []string, ends: []string, link_data: Maybe(Link_Info)) -> ^shared.Error {
	id: Maybe(string)
	if data, has := link_data.?; has {
		if raw, has_id := data.id.?; has_id {
			// `replace('@', '')`: the first one.
			id, _ = strings.replace(raw, "@", "", 1)
		}
	}
	last_start := starts[len(starts) - 1]
	first_end := ends[0]
	for start in starts {
		for end in ends {
			add_single_link(db, start, end, link_data, start == last_start && end == first_end ? id : nil) or_return
		}
	}
	return nil
}

update_link_interpolate :: proc(db: ^Agentflow_Db, positions: []string, interpolate: string) -> ^shared.Error {
	for pos in positions {
		if pos == "default" {
			db.default_interpolate = interpolate
		} else {
			edge := edge_at(db, pos) or_return
			edge.interpolate = interpolate
		}
	}
	return nil
}

update_link :: proc(db: ^Agentflow_Db, positions: []string, style: ^[dynamic]string) -> ^shared.Error {
	for pos in positions {
		if pos == "default" {
			db.default_edge_style = style
			continue
		}
		edge := edge_at(db, pos) or_return
		edge.style = style
		if len(style) > 0 {
			fill := false
			for s in style {
				if strings.has_prefix(s, "fill") {
					fill = true
					break
				}
			}
			if !fill {
				append(style, "fill:none")
			}
		}
	}
	return nil
}

// Mermaid checks the bounds only for a numeric index and crashes on the strings its own parser passes.
@(private = "file")
edge_at :: proc(db: ^Agentflow_Db, pos: string) -> (^Agent_Edge, ^shared.Error) {
	// `this.edges[Number(pos)]`: a position is digits, so the number is a whole one, but it can
	// be past the range of an `int`.
	index := shared.js_string_to_number(pos)
	if index >= f64(len(db.edges)) || index < 0 || index != math.floor(index) {
		return nil, shared.new_error(
			concat(
				"The index ",
				pos,
				" for linkStyle is out of bounds. Valid indices for linkStyle are between 0 and ",
				shared.js_number(f64(len(db.edges) - 1)),
				". (Help: Ensure that the index is within the range of existing edges.)",
			),
			.Semantic,
			{type = "agentflow"},
		)
	}
	return db.edges[int(index)], nil
}

add_class :: proc(db: ^Agentflow_Db, ids: string, styles: []string) {
	joined := strings.join(styles, ",")
	joined, _ = strings.replace_all(joined, "\\,", "§§§")
	joined, _ = strings.replace_all(joined, ",", ";")
	joined, _ = strings.replace_all(joined, "§§§", ",")
	style := strings.split(joined, ";")
	for id in strings.split(ids, ",") {
		class_node := db.classes[id]
		if class_node == nil {
			class_node = new(Agent_Class_Def)
			class_node^ = {
				id          = id,
				styles      = make([dynamic]string),
				text_styles = make([dynamic]string),
			}
			db.classes[id] = class_node
			append(&db.class_list, class_node)
		}
		for s in style {
			if strings.contains(s, "color") {
				replaced, _ := strings.replace(s, "fill", "bgFill", 1)
				append(&class_node.text_styles, replaced)
			}
			append(&class_node.styles, s)
		}
	}
}

set_direction :: proc(db: ^Agentflow_Db, dir: string) {
	d := shared.js_trim(dir)
	if strings.contains_rune(d, '<') {
		d = "RL"
	}
	if strings.contains_rune(d, '^') {
		d = "BT"
	}
	if strings.contains_rune(d, '>') {
		d = "LR"
	}
	if strings.contains_rune(d, 'v') {
		d = "TB"
	}
	if d == "TD" {
		d = "TB"
	}
	db.direction = d
}

set_class :: proc(db: ^Agentflow_Db, ids: string, class_name: string) {
	for id in strings.split(ids, ",") {
		if node := db.nodes[id]; node != nil {
			append(&node.classes, class_name)
		}
		if edge := db.edge_by_id[id]; edge != nil {
			append(&edge.classes, class_name)
		}
		if subgraph := db.subgraph_lookup[id]; subgraph != nil {
			append(&subgraph.classes, class_name)
		}
	}
}

set_tooltip :: proc(db: ^Agentflow_Db, ids: string, tooltip: Maybe(string)) {
	tooltip, has := tooltip.?
	if !has {
		return
	}
	for id in strings.split(ids, ",") {
		shared.ordered_set(&db.tooltips, id, tooltip)
	}
}

set_link :: proc(db: ^Agentflow_Db, ids: string, link: string, target: Maybe(string) = nil) {
	url := shared.js_trim(link)
	for id in strings.split(ids, ",") {
		if vertex := db.nodes[id]; vertex != nil {
			vertex.link = url != "" ? shared.safe_url(url) : nil
			vertex.link_target = target
		}
	}
	set_class(db, ids, "clickable")
}

// Callbacks are never executed; the node is only marked clickable, as in Mermaid's strict mode.
set_click_event :: proc(db: ^Agentflow_Db, ids: string, _function_name: Maybe(string) = nil, _function_args: Maybe(string) = nil) {
	set_class(db, ids, "clickable")
}

set_acc_title :: proc(db: ^Agentflow_Db, text: string) {
	// text.replace(/^\s+/g, '')
	db.acc_title = shared.js_trim_start(text)
}

set_acc_description :: proc(db: ^Agentflow_Db, text: string) {
	db.acc_descr = common.collapse_indents(text)
}

// /\s/.test(text)
@(private = "file")
has_space :: proc(text: string) -> bool {
	it := shared.Runes{s = text}
	for r in shared.next_rune(&it) {
		if shared.is_space(r) {
			return true
		}
	}
	return false
}

add_sub_graph :: proc(db: ^Agentflow_Db, id_text: ^Flow_Text, list: []Doc_Item, title_text: ^Flow_Text) -> string {
	id: Maybe(string)
	if id_text != nil {
		id = shared.js_trim(id_text.text)
	}
	title := title_text != nil ? title_text.text : ""
	if id_text != nil && id_text == title_text && has_space(title) {
		id = nil
	}

	seen := make(map[string]struct{})
	node_list := make([dynamic]string)
	dir: Maybe(string)
	for entry in list {
		switch e in entry {
		case string:
			if shared.js_trim(e) != "" && !(e in seen) {
				seen[e] = {}
				append(&node_list, e)
			}
		case []string:
			for item in e {
				if shared.js_trim(item) != "" && !(item in seen) {
					seen[item] = {}
					append(&node_list, item)
				}
			}
		case Doc_Dir:
			dir = e.value
		}
	}
	if dir == nil && (db.options.inherit_dir.? or_else false) {
		dir = db.direction
		if dir == nil {
			dir = db.options.direction
		}
	}

	sub_id := id.? or_else concat("subGraph", shared.js_int(db.sub_count))
	db.sub_count += 1

	// A flow never contains itself, a globally scoped node, or a node another flow already holds.
	nodes := make([dynamic]string)
	for node_id in node_list {
		if node_id != sub_id && !(node_id in db.global_nodes) && !(node_id in db.members) {
			append(&nodes, node_id)
		}
	}
	for node_id in nodes {
		db.members[node_id] = {}
	}

	if existing := db.subgraph_lookup[sub_id]; existing != nil {
		// A repeated id adds its members to the first flow; its title and direction win.
		append(&existing.nodes, ..nodes[:])
		if shared.js_trim(title) != "" {
			existing.title = shared.js_trim(title)
		}
		if d, ok := dir.?; ok && d != "" {
			existing.dir = d
		}
		return sub_id
	}
	subgraph := new(Agent_Subgraph)
	subgraph^ = {
		id         = sub_id,
		nodes      = nodes,
		title      = shared.js_trim(title),
		classes    = make([dynamic]string),
		dir        = dir,
		label_type = title_text != nil ? title_text.type : label_type(nil),
		type       = "flow",
	}
	append(&db.subgraphs, subgraph)
	db.subgraph_lookup[sub_id] = subgraph
	return sub_id
}

// Every node named inside a `global` block stays out of the flows that mention it.
add_global :: proc(db: ^Agentflow_Db, list: []Doc_Item) {
	release := false
	add :: proc(db: ^Agentflow_Db, item: string, release: ^bool) {
		id := shared.js_trim(item)
		if id == "" {
			return
		}
		db.global_nodes[id] = {}
		if id in db.members {
			delete_key(&db.members, id)
			release^ = true
		}
	}
	for entry in list {
		#partial switch e in entry {
		case string:
			add(db, e, &release)
		case []string:
			for item in e {
				add(db, item, &release)
			}
		}
	}
	if !release {
		return
	}
	// The upstream's `filter` makes a new array for each flow. Here the list of a flow is
	// filtered in its place: a `global` block for each node made an array for each flow each time.
	for subgraph in db.subgraphs {
		kept := 0
		for node_id in subgraph.nodes {
			if !(node_id in db.global_nodes) {
				subgraph.nodes[kept] = node_id
				kept += 1
			}
		}
		resize(&subgraph.nodes, kept)
	}
}

add_connector :: proc(db: ^Agentflow_Db, text_obj: ^Flow_Text, title_obj: ^Flow_Text = nil) -> string {
	if text_obj == nil {
		return ""
	}
	id := shared.js_trim(text_obj.text)
	if id == "" {
		return ""
	}
	title := title_obj != nil ? shared.js_trim(title_obj.text) : ""
	if connector := db.connectors[id]; connector == nil {
		created := new(Agent_Node)
		created^ = {
			id           = id,
			label_type   = .Text,
			styles       = make([dynamic]string),
			classes      = make([dynamic]string),
			is_connector = true,
			text         = len(title) > 0 ? title : id,
		}
		db.connectors[id] = created
		append(&db.connector_list, created)
		if old := db.nodes[id]; old != nil {
			for &n in db.node_list {
				if n == old {
					n = created
				}
			}
		} else {
			append(&db.node_list, created)
		}
		db.nodes[id] = created
	} else if len(title) > 0 {
		connector.text = title
	}
	return id
}

destruct_link :: proc(db: ^Agentflow_Db, end: string, start: Maybe(string) = nil) -> Link_Info {
	info := destruct_end_link(end)
	if start, has := start.?; has && start != "" {
		// The first half of a split arrow only says whether the line is dotted.
		stroke := strings.contains_rune(start, '.') ? "dotted" : "normal"
		if stroke != info.stroke {
			return {type = "INVALID", stroke = "INVALID"}
		}
	}
	info.edge_semantic = edge_semantic(info.type, info.stroke)
	return info
}

subgraph :: proc(db: ^Agentflow_Db, id: string) -> ^Agent_Subgraph {
	return db.subgraph_lookup[id]
}

vertex_kind :: proc(db: ^Agentflow_Db, vertex: ^Agent_Node) -> Vertex_Kind {
	if is_tool_definition(vertex) {
		return .Tool
	}
	shape := resolve_shape_alias(vertex.type).? or_else ""
	switch shape {
	case "hexagon", "hex":
		return .Action
	case "lean-right", "lean_right":
		return .Input
	case "lin-doc", "lined-document":
		return .Refdoc
	case "diamond":
		return .Decision
	}
	return .Task
}

semantic_model :: proc(db: ^Agentflow_Db) -> Semantic_Model {
	vertices := make([dynamic]Semantic_Vertex)
	connectors := make([dynamic]Semantic_Connector)
	for v in db.node_list {
		id := v.id
		if id in db.subgraph_lookup {
			continue
		}
		metadata := semantic_metadata(v.metadata)
		if v.is_connector {
			connector := Semantic_Connector {
				id       = id,
				metadata = metadata,
			}
			if text, ok := v.text.?; ok && text != id {
				connector.title = text
			}
			append(&connectors, connector)
			continue
		}
		vertex := Semantic_Vertex {
			id          = id,
			label       = v.text,
			shape       = resolve_shape_alias(v.type),
			vertex_kind = vertex_kind(db, v),
			metadata    = metadata,
		}
		append(&vertices, vertex)
	}

	edges := make([]Semantic_Edge, len(db.edges))
	for e, i in db.edges {
		edge := Semantic_Edge {
			start         = e.start,
			end           = e.end,
			id            = e.id,
			type          = e.type,
			stroke        = e.stroke,
			edge_semantic = e.edge_semantic,
			length        = e.length,
		}
		if len(e.text) > 0 {
			edge.label = e.text
		}
		if e.metadata != nil && len(e.metadata.entries) > 0 {
			copied := shared.yaml_object_make()
			for entry in shared.yaml_entries(e.metadata) {
				shared.yaml_set(copied, entry.key, entry.value)
			}
			edge.metadata = copied
		}
		edges[i] = edge
	}

	sub_graphs := make([]Semantic_Subgraph, len(db.subgraphs))
	for sg, i in db.subgraphs {
		sub_graphs[i] = {
			id        = sg.id,
			nodes     = sg.nodes[:],
			type      = sg.type,
			title     = sg.title,
			direction = sg.dir,
			metadata  = semantic_metadata(sg.metadata),
		}
	}

	return {
		direction = db.direction,
		vertices = vertices[:],
		edges = edges,
		sub_graphs = sub_graphs,
		connectors = connectors[:],
		diagnostics = db.diagnostics[:],
	}
}

@(private = "file")
position :: proc(db: ^Agentflow_Db, loc: Maybe(Loc)) -> Element_Position {
	l, has := loc.?
	start_line := has ? l.first_line : 0
	start_column := has ? l.first_column : 0
	return {
		start_line = start_line + db.line_offset,
		start_column = start_column,
		end_line = (has ? l.last_line : start_line) + db.line_offset,
		end_column = has ? l.last_column : start_column,
		// Mermaid builds its parser without ranges, so these are always zero.
		start_index = 0,
		end_index = 0,
	}
}

@(private = "file")
push_mapping :: proc(db: ^Agentflow_Db, id: string, type: Statement_Type, position: Element_Position) -> ^Element_Mapping {
	mapping := new(Element_Mapping)
	mapping^ = {id, type, position}
	append(&db.mappings, mapping)
	if !(id in db.first_mapping) {
		db.first_mapping[id] = mapping
	}
	return mapping
}

add_vertex_mapping :: proc(db: ^Agentflow_Db, id: string, shape: Maybe(string), loc: Maybe(Loc)) {
	if id == "" {
		return
	}
	mapping := push_mapping(db, id, .Vertex, position(db, loc))
	// A bare reference becomes an attachment if a metadata block follows it.
	if shape == nil {
		db.bare_mappings[mapping] = {}
	}
}

// Widens a node's span over the metadata block that follows it.
extend_vertex_mapping :: proc(db: ^Agentflow_Db, id: string, loc: Maybe(Loc)) {
	if id == "" || loc == nil {
		return
	}
	end := position(db, loc)
	#reverse for m in db.mappings {
		if m.type != .Vertex || m.id != id {
			continue
		}
		if m in db.bare_mappings {
			delete_key(&db.bare_mappings, m)
			m.type = .Attachment
		}
		p := &m.position
		if end.end_line > p.end_line || (end.end_line == p.end_line && end.end_column > p.end_column) {
			p.end_line = end.end_line
			p.end_column = end.end_column
		}
		return
	}
	push_mapping(db, id, .Attachment, end)
}

add_edge_mapping :: proc(db: ^Agentflow_Db, to_nodes: []string, loc: Maybe(Loc)) {
	ids := make([dynamic]string)
	for n in to_nodes {
		if n != "" {
			append(&ids, n)
		}
	}
	push_mapping(db, len(ids) > 0 ? strings.join(ids[:], ">") : "edge", .Edge, position(db, loc))
}

@(private = "file")
block_mapping :: proc(db: ^Agentflow_Db, id: string, type: Statement_Type, start_loc: Maybe(Loc), end_loc: Maybe(Loc)) {
	if id == "" {
		return
	}
	start := position(db, start_loc)
	end := end_loc != nil ? position(db, end_loc) : start
	push_mapping(
		db,
		id,
		type,
		{
			start_line = start.start_line,
			start_column = start.start_column,
			end_line = end.end_line,
			end_column = end.end_column,
			start_index = 0,
			end_index = 0,
		},
	)
}

add_subgraph_mapping :: proc(db: ^Agentflow_Db, id: ^Flow_Text, start_loc: Maybe(Loc), end_loc: Maybe(Loc)) {
	block_mapping(db, id != nil ? id.text : "", .Subgraph, start_loc, end_loc)
}

add_connector_mapping :: proc(db: ^Agentflow_Db, text_obj: ^Flow_Text, start_loc: Maybe(Loc), end_loc: Maybe(Loc)) {
	block_mapping(db, text_obj != nil ? shared.js_trim(text_obj.text) : "", .Connector, start_loc, end_loc)
}

@(private = "file")
emit :: proc(db: ^Agentflow_Db, id: Diagnostic_Id, severity: Severity, message: string, node_id: Maybe(string), edge_id: Maybe(string)) {
	anchor := node_id
	if anchor == nil {
		anchor = edge_id
	}
	diagnostic := new(Diagnostic)
	diagnostic^ = {
		id       = id,
		severity = severity,
		message  = message,
	}
	if n, ok := node_id.?; ok && n != "" {
		diagnostic.node_id = n
	} else if e, has := edge_id.?; has && e != "" {
		diagnostic.edge_id = e
	}
	if a, ok := anchor.?; ok && a != "" {
		if mapping := db.first_mapping[a]; mapping != nil {
			diagnostic.position = &mapping.position
		}
	}

	// The graph may be built more than once; each finding is recorded once.
	key := anchor.? or_else ""
	if same, ok := &db.reported[key]; ok {
		for d in same {
			if d.id == id && d.severity == severity && d.message == message && d.node_id == diagnostic.node_id && d.edge_id == diagnostic.edge_id {
				return
			}
		}
		append(same, diagnostic)
	} else {
		list := make([dynamic]^Diagnostic)
		append(&list, diagnostic)
		db.reported[key] = list
	}
	append(&db.diagnostics, diagnostic)
}

emit_warning :: proc(db: ^Agentflow_Db, id: Diagnostic_Id, message: string, node_id: Maybe(string) = nil, edge_id: Maybe(string) = nil) {
	emit(db, id, .Warning, message, node_id, edge_id)
}

emit_error :: proc(db: ^Agentflow_Db, id: Diagnostic_Id, message: string, node_id: Maybe(string) = nil, edge_id: Maybe(string) = nil) {
	emit(db, id, .Error, message, node_id, edge_id)
}
