// Port of src/diagrams/flowchart/db.ts.
package diagram_flowchart

import "core:math"
import "core:strings"
import shared "../../shared"

Flow_Db_Options :: struct {
	max_edges:   Maybe(f64),
	inherit_dir: Maybe(bool),
	direction:   Maybe(string),
	warn:        proc(message: string),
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
count_char :: proc(ch: u8, str: string) -> int {
	count := 0
	for i in 0 ..< len(str) {
		if str[i] == ch {
			count += 1
		}
	}
	return count
}

// The upstream's `{ type: string; stroke: string; length?: number }`.
@(private = "file")
Link_Shape :: struct {
	type:   string,
	stroke: string,
	length: Maybe(int),
}

// A link is ASCII once its blanks are trimmed, so bytes are its characters.
@(private = "file")
destruct_start_link :: proc(raw: string) -> Link_Shape {
	str := shared.js_trim(raw)
	type := "arrow_open"
	if len(str) > 0 {
		switch str[0] {
		case '<':
			type = "arrow_point"
			str = str[1:]
		case 'x':
			type = "arrow_cross"
			str = str[1:]
		case 'o':
			type = "arrow_circle"
			str = str[1:]
		}
	}
	stroke := "normal"
	if strings.contains_rune(str, '=') {
		stroke = "thick"
	}
	if strings.contains_rune(str, '.') {
		stroke = "dotted"
	}
	return {type, stroke, nil}
}

@(private = "file")
destruct_end_link :: proc(raw: string) -> Link_Shape {
	str := shared.js_trim(raw)
	line := str[:max(len(str) - 1, 0)]
	type := "arrow_open"
	last := str[len(line):]
	switch last {
	case "x":
		type = "arrow_cross"
		if strings.has_prefix(str, "x") {
			type = strings.concatenate({"double_", type})
			line = line[min(1, len(line)):]
		}
	case ">":
		type = "arrow_point"
		if strings.has_prefix(str, "<") {
			type = strings.concatenate({"double_", type})
			line = line[min(1, len(line)):]
		}
	case "o":
		type = "arrow_circle"
		if strings.has_prefix(str, "o") {
			type = strings.concatenate({"double_", type})
			line = line[min(1, len(line)):]
		}
	}
	stroke := "normal"
	length := len(line) - 1
	if strings.has_prefix(line, "=") {
		stroke = "thick"
	}
	if strings.has_prefix(line, "~") {
		stroke = "invisible"
	}
	dots := count_char('.', line)
	if dots != 0 {
		stroke = "dotted"
		length = dots
	}
	return {type, stroke, length}
}

// The upstream's class. The model's fields come first (`using`), and then the ones the class
// keeps to itself.
Flow_Db :: struct {
	using model:      Flowchart_Model,
	subgraph_lookup:  map[string]^Flow_Subgraph,
	members:          map[string]struct{},
	edge_by_id:       map[string]^Flow_Edge,
	pair_count:       map[string]int,
	sub_count:        int,
	options:          Flow_Db_Options,
}

flow_db_make :: proc(options: Flow_Db_Options = {}) -> ^Flow_Db {
	db := new(Flow_Db)
	db.options = options
	db.nodes = make(map[string]^Flow_Node)
	db.node_list = make([dynamic]^Flow_Node)
	db.edges = make([dynamic]^Flow_Edge)
	db.subgraphs = make([dynamic]^Flow_Subgraph)
	db.classes = make(map[string]^Flow_Class_Def)
	db.class_list = make([dynamic]^Flow_Class_Def)
	db.tooltips = make(map[string]string)
	db.tooltip_keys = make([dynamic]string)
	db.subgraph_lookup = make(map[string]^Flow_Subgraph)
	db.members = make(map[string]struct{})
	db.edge_by_id = make(map[string]^Flow_Edge)
	db.pair_count = make(map[string]int)
	return db
}

// `Number(value)` of a value read from YAML.
@(private = "file")
yaml_number :: proc(value: shared.Yaml_Value) -> (f64, ^shared.Error) {
	if !shared.yaml_coercible(value) {
		return 0, shared.new_error(shared.TO_PRIMITIVE_ERROR, .Plain)
	}
	return yaml_number_of(value), nil
}

@(private = "file")
yaml_number_of :: proc(value: shared.Yaml_Value) -> f64 {
	switch v in value {
	case shared.Yaml_Null:
		return 0
	case bool:
		return v ? 1 : 0
	case f64:
		return v
	case string:
		return shared.js_string_to_number(v)
	case shared.Yaml_Array, ^shared.Yaml_Object:
		return shared.js_string_to_number(shared.yaml_string(v))
	}
	return math.nan_f64() // undefined
}

// `doc[key]`; nil (undefined) when `doc` is undefined or lacks the key.
@(private = "file")
field :: proc(doc: ^shared.Yaml_Object, key: string) -> shared.Yaml_Value {
	value, _ := shared.yaml_get(doc, key)
	return value
}

add_vertex :: proc(
	db: ^Flow_Db,
	id: string,
	text_obj: Maybe(Flow_Text) = nil,
	type: Maybe(string) = nil,
	style: Maybe([]string) = nil,
	classes: Maybe([]string) = nil,
	dir: Maybe(string) = nil,
	props: ^shared.Yaml_Object = nil,
	metadata: Maybe(string) = nil,
) -> ^shared.Error {
	if id == "" || shared.js_trim(id) == "" {
		return nil
	}

	doc: ^shared.Yaml_Object
	if metadata, has := metadata.?; has {
		yaml :=
			strings.contains_rune(metadata, '\n') ? strings.concatenate({metadata, "\n"}) : strings.concatenate({"{\n", metadata, "\n}"})
		parsed, err := shared.parse_yaml(yaml)
		if err != nil {
			return shared.new_error(
				strings.concatenate({"Metadata of \"", id, "\" is not valid YAML. ", err.message}),
				.Syntax,
				{type = "flowchart"},
			)
		}
		doc, _ = shared.yaml_record(parsed)
	}

	subgraph := db.subgraph_lookup[id]
	if subgraph != nil && doc != nil {
		merged := shared.yaml_object_make()
		for entry in shared.yaml_entries(subgraph.metadata) {
			shared.yaml_set(merged, entry.key, entry.value)
		}
		for entry in shared.yaml_entries(doc) {
			shared.yaml_set(merged, entry.key, entry.value)
		}
		subgraph.metadata = merged
		return nil
	}

	if edge := db.edge_by_id[id]; edge != nil {
		if value := field(doc, "animate"); value != nil {
			edge.animate = value
		}
		if value := field(doc, "animation"); value != nil {
			edge.animation = value
		}
		if value := field(doc, "curve"); value != nil {
			edge.interpolate = value
		}
		return nil
	}

	vertex := db.nodes[id]
	if vertex == nil {
		if text_obj == nil && type == nil && style != nil {
			if db.options.warn != nil {
				db.options.warn(
					strings.concatenate(
						{
							"Style applied to unknown node \"",
							id,
							"\". This may indicate a typo. The node will be created automatically.",
						},
					),
				)
			}
		}
		vertex = new(Flow_Node)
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
		vertex.props = props != nil ? props : shared.yaml_object_make()
	} else if props != nil {
		for entry in shared.yaml_entries(props) {
			shared.yaml_set(vertex.props, entry.key, entry.value)
		}
	}

	if doc == nil {
		return nil
	}

	if value := field(doc, "shape"); shared.yaml_truthy(value) {
		shape := shared.yaml_to_string(value) or_return
		if shape != shared.js_lower(shape) || strings.contains_rune(shape, '_') {
			return shared.new_error(
				strings.concatenate({"No such shape: ", shape, ". Shape names should be lowercase."}),
				.Semantic,
				{type = "flowchart"},
			)
		}
		if !is_valid_shape(shape) {
			return shared.new_error(strings.concatenate({"No such shape: ", shape, "."}), .Semantic, {type = "flowchart"})
		}
		vertex.type = shape
	}
	label_value := field(doc, "label")
	label, label_is_string := label_value.(string)
	if shared.yaml_truthy(label_value) {
		vertex.text = shared.yaml_to_string(label_value) or_return
		vertex.label_type = label_type(field(doc, "labelType"))
	}
	// `!label?.trim() && vertex.text === id`
	unlabeled :: proc(label: string, is_string: bool, vertex: ^Flow_Node, id: string) -> bool {
		text, has := vertex.text.?
		return (!is_string || shared.js_trim(label) == "") && has && text == id
	}
	if value := field(doc, "icon"); shared.yaml_truthy(value) {
		vertex.icon = shared.yaml_to_string(value) or_return
		if unlabeled(label, label_is_string, vertex, id) {
			vertex.text = ""
		}
	}
	if value := field(doc, "form"); shared.yaml_truthy(value) {
		vertex.form = shared.yaml_to_string(value) or_return
	}
	if value := field(doc, "pos"); shared.yaml_truthy(value) {
		vertex.pos = shared.yaml_to_string(value) or_return
	}
	if value := field(doc, "img"); shared.yaml_truthy(value) {
		vertex.img = shared.yaml_to_string(value) or_return
		if unlabeled(label, label_is_string, vertex, id) {
			vertex.text = ""
		}
	}
	if value := field(doc, "constraint"); shared.yaml_truthy(value) {
		vertex.constraint = shared.yaml_to_string(value) or_return
	}
	if value := field(doc, "w"); shared.yaml_truthy(value) {
		vertex.asset_width = yaml_number(value) or_return
	}
	if value := field(doc, "h"); shared.yaml_truthy(value) {
		vertex.asset_height = yaml_number(value) or_return
	}
	return nil
}

add_single_link :: proc(db: ^Flow_Db, start: string, end: string, type: Maybe(Link_Info), id: Maybe(string) = nil) -> ^shared.Error {
	edge := new(Flow_Edge)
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
	info, has_info := type.?
	if has_info {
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
	}
	pair := strings.concatenate({start, "\x00", end})
	count := db.pair_count[pair] or_else 0
	if id, has := id.?; has && id != "" && !(id in db.edge_by_id) {
		edge.id = id
		edge.is_user_defined_id = true
	} else {
		edge.id = strings.concatenate({"L_", start, "_", end, "_", shared.js_int(count == 0 ? 0 : count + 1)})
	}

	if max, has := db.options.max_edges.?; has && f64(len(db.edges)) >= max {
		return shared.new_error(
			strings.concatenate({"Edge limit exceeded. The limit is ", shared.js_number(max), "."}),
			.Limit,
			{type = "flowchart"},
		)
	}
	append(&db.edges, edge)
	db.pair_count[pair] = count + 1
	edge_id := edge.id.?
	if !(edge_id in db.edge_by_id) {
		db.edge_by_id[edge_id] = edge
	}
	return nil
}

add_link :: proc(db: ^Flow_Db, starts: []string, ends: []string, link_data: Maybe(Link_Info)) -> ^shared.Error {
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

update_link_interpolate :: proc(db: ^Flow_Db, positions: []string, interpolate: string) -> ^shared.Error {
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

update_link :: proc(db: ^Flow_Db, positions: []string, style: ^[dynamic]string) -> ^shared.Error {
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

@(private = "file")
edge_at :: proc(db: ^Flow_Db, pos: string) -> (^Flow_Edge, ^shared.Error) {
	// `this.edges[Number(pos)]`: a position is digits, so the number is a whole one, but it can
	// be past the range of an `int`.
	index := shared.js_string_to_number(pos)
	if index >= f64(len(db.edges)) || index < 0 || index != math.floor(index) {
		return nil, shared.new_error(
			strings.concatenate(
				{
					"The index ",
					pos,
					" for linkStyle is out of bounds. Valid indices for linkStyle are between 0 and ",
					shared.js_number(f64(len(db.edges) - 1)),
					". (Help: Ensure that the index is within the range of existing edges.)",
				},
			),
			.Semantic,
			{type = "flowchart"},
		)
	}
	return db.edges[int(index)], nil
}

add_class :: proc(db: ^Flow_Db, ids: string, styles: []string) {
	joined := strings.join(styles, ",")
	joined, _ = strings.replace_all(joined, "\\,", "§§§")
	joined, _ = strings.replace_all(joined, ",", ";")
	joined, _ = strings.replace_all(joined, "§§§", ",")
	style := strings.split(joined, ";")
	for id in strings.split(ids, ",") {
		class_node := db.classes[id]
		if class_node == nil {
			class_node = new(Flow_Class_Def)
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

set_direction :: proc(db: ^Flow_Db, dir: string) {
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

set_class :: proc(db: ^Flow_Db, ids: string, class_name: string) {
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

set_tooltip :: proc(db: ^Flow_Db, ids: string, tooltip: Maybe(string)) {
	tooltip, has := tooltip.?
	if !has {
		return
	}
	for id in strings.split(ids, ",") {
		if !(id in db.tooltips) {
			append(&db.tooltip_keys, id)
		}
		db.tooltips[id] = tooltip
	}
}

set_link :: proc(db: ^Flow_Db, ids: string, link: string, target: Maybe(string) = nil) {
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
set_click_event :: proc(db: ^Flow_Db, ids: string, _function_name: Maybe(string) = nil, _function_args: Maybe(string) = nil) {
	set_class(db, ids, "clickable")
}

set_acc_title :: proc(db: ^Flow_Db, text: string) {
	// text.replace(/^\s+/g, '')
	db.acc_title = shared.js_trim_start(text)
}

set_acc_description :: proc(db: ^Flow_Db, text: string) {
	// text.replace(/\n\s+/g, '\n'): a line break and the blanks after it are one line break.
	b := strings.builder_make()
	i := 0
	for i < len(text) {
		if text[i] == '\n' {
			strings.write_byte(&b, '\n')
			i += 1
			for i < len(text) {
				r := shared.rune_at(text, i)
				if !shared.is_space(r) {
					break
				}
				i += shared.width_at(text, i)
			}
		} else {
			strings.write_byte(&b, text[i])
			i += 1
		}
	}
	db.acc_descr = strings.to_string(b)
}

add_sub_graph :: proc(db: ^Flow_Db, id_text: ^Flow_Text, list: []Doc_Item, title_text: ^Flow_Text) -> string {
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
	if dir == nil {
		if db.options.inherit_dir.? or_else false {
			dir = db.direction
			if dir == nil {
				dir = db.options.direction
			}
		}
	}

	sub_id := id.? or_else strings.concatenate({"subGraph", shared.js_int(db.sub_count)})
	db.sub_count += 1

	subgraph := new(Flow_Subgraph)
	subgraph^ = {
		id         = sub_id,
		nodes      = node_list,
		title      = shared.js_trim(title),
		classes    = make([dynamic]string),
		dir        = dir,
		label_type = title_text != nil ? title_text.type : label_type(nil),
	}
	// A node belongs to the first subgraph that lists it, and a subgraph never contains itself.
	kept := make([dynamic]string)
	for node_id in node_list {
		if !(node_id in db.members) && node_id != sub_id {
			append(&kept, node_id)
		}
	}
	subgraph.nodes = kept
	for node_id in subgraph.nodes {
		db.members[node_id] = {}
	}

	existing := db.subgraph_lookup[sub_id]
	if existing != nil {
		append(&existing.nodes, ..subgraph.nodes[:])
	} else {
		append(&db.subgraphs, subgraph)
	}
	db.subgraph_lookup[sub_id] = existing != nil ? existing : subgraph
	return sub_id
}

// /\s/.test(text)
@(private = "file")
has_space :: proc(text: string) -> bool {
	for r in text {
		if shared.is_space(r) {
			return true
		}
	}
	return false
}

exists :: proc(db: ^Flow_Db, all: []^Flow_Subgraph, id: string) -> bool {
	for sg in all {
		for node in sg.nodes {
			if node == id {
				return true
			}
		}
	}
	return false
}

make_uniq :: proc(db: ^Flow_Db, sg: ^Flow_Subgraph, all: []^Flow_Subgraph) -> []string {
	taken := make(map[string]struct{})
	for other in all {
		for id in other.nodes {
			taken[id] = {}
		}
	}
	nodes := make([dynamic]string)
	for id in sg.nodes {
		if !(id in taken) {
			append(&nodes, id)
		}
	}
	return nodes[:]
}

destruct_link :: proc(db: ^Flow_Db, end: string, start: Maybe(string) = nil) -> Link_Info {
	info := destruct_end_link(end)
	start, has := start.?
	if !has || start == "" {
		return {type = info.type, stroke = info.stroke, length = info.length}
	}
	start_info := destruct_start_link(start)
	if start_info.stroke != info.stroke {
		return {type = "INVALID", stroke = "INVALID"}
	}
	if start_info.type == "arrow_open" {
		start_info.type = info.type
	} else {
		if start_info.type != info.type {
			return {type = "INVALID", stroke = "INVALID"}
		}
		start_info.type = strings.concatenate({"double_", start_info.type})
	}
	if start_info.type == "double_arrow" {
		start_info.type = "double_arrow_point"
	}
	start_info.length = info.length
	return {type = start_info.type, stroke = start_info.stroke, length = start_info.length}
}

subgraph :: proc(db: ^Flow_Db, id: string) -> ^Flow_Subgraph {
	return db.subgraph_lookup[id]
}
