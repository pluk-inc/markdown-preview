// Port of src/diagrams/wardley/builder.ts.
package diagram_wardley

import "core:strings"
import shared "../../shared"

Source_Strategy :: enum u8 {
	Build,
	Buy,
	Outsource,
	Market,
}

SOURCE_STRATEGY_NAMES := [Source_Strategy]string {
	.Build     = "build",
	.Buy       = "buy",
	.Outsource = "outsource",
	.Market    = "market",
}

Flow :: enum u8 {
	Forward,
	Backward,
	Bidirectional,
}

FLOW_NAMES := [Flow]string {
	.Forward       = "forward",
	.Backward      = "backward",
	.Bidirectional = "bidirectional",
}

// Coordinates are percentages: x is evolution, y is visibility.
Wardley_Node :: struct {
	id:                 string,
	label:              string,
	x:                  Maybe(f64),
	y:                  Maybe(f64),
	// 'anchor', 'component', or 'pipeline-component'
	class_name:         Maybe(string),
	label_offset_x:     Maybe(f64),
	label_offset_y:     Maybe(f64),
	in_pipeline:        Maybe(bool),
	is_pipeline_parent: Maybe(bool),
	inertia:            Maybe(bool),
	source_strategy:    Maybe(Source_Strategy),
}

Wardley_Link :: struct {
	source: string,
	target: string,
	dashed: Maybe(bool),
	label:  Maybe(string),
	flow:   Maybe(Flow),
}

Wardley_Trend :: struct {
	node_id:  string,
	target_x: f64,
	target_y: f64,
}

Wardley_Pipeline :: struct {
	node_id:       string,
	component_ids: [dynamic]string,
}

Wardley_Point :: struct {
	x: f64,
	y: f64,
}

Wardley_Annotation :: struct {
	number:      f64,
	coordinates: []Wardley_Point,
	text:        Maybe(string),
}

Wardley_Note :: struct {
	text: string,
	x:    f64,
	y:    f64,
}

Wardley_Force :: struct {
	name: string,
	x:    f64,
	y:    f64,
}

Wardley_Axes_Config :: struct {
	x_label:          Maybe(string),
	y_label:          Maybe(string),
	stages:           Maybe([]string),
	// Right edge of each stage, from 0 to 1.
	stage_boundaries: Maybe([]f64),
}

Wardley_Size :: struct {
	width:  f64,
	height: f64,
}

Wardley_Build_Result :: struct {
	nodes:           []^Wardley_Node,
	links:           []Wardley_Link,
	trends:          []Wardley_Trend,
	pipelines:       []^Wardley_Pipeline,
	annotations:     []Wardley_Annotation,
	notes:           []Wardley_Note,
	accelerators:    []Wardley_Force,
	deaccelerators:  []Wardley_Force,
	annotations_box: Maybe(Wardley_Point),
	axes:            Wardley_Axes_Config,
	size:            Maybe(Wardley_Size),
}

// The upstream's class. Each `Map` keeps its keys in a list beside it, in the order they were
// added.
Wardley_Builder :: struct {
	nodes:           map[string]^Wardley_Node,
	node_order:      [dynamic]string,
	labels:          Maybe(map[string]string),
	links:           [dynamic]Wardley_Link,
	trends:          map[string]Wardley_Trend,
	trend_order:     [dynamic]string,
	pipelines:       map[string]^Wardley_Pipeline,
	pipeline_order:  [dynamic]string,
	annotations:     [dynamic]Wardley_Annotation,
	notes:           [dynamic]Wardley_Note,
	accelerators:    [dynamic]Wardley_Force,
	deaccelerators:  [dynamic]Wardley_Force,
	annotations_box: Maybe(Wardley_Point),
	axes:            Wardley_Axes_Config,
	size:            Maybe(Wardley_Size),
}

wardley_builder_make :: proc() -> ^Wardley_Builder {
	b := new(Wardley_Builder)
	b.nodes = make(map[string]^Wardley_Node)
	b.trends = make(map[string]Wardley_Trend)
	b.pipelines = make(map[string]^Wardley_Pipeline)
	return b
}

// A node added again keeps its class and label offsets unless the new one sets them.
//
// The upstream spreads the new node over the old one: a key that the new node has replaces the
// old value, also with `undefined`. Every node has `id`, `label`, `x`, `y` and `className`; a
// component's and a pipeline component's also have `inertia` and `sourceStrategy`
// (`full`), an anchor's do not.
add_node :: proc(b: ^Wardley_Builder, node: Wardley_Node, full: bool) {
	existing, found := b.nodes[node.id]
	if !found {
		existing = new(Wardley_Node)
		existing^ = {id = node.id, label = node.label}
		append(&b.node_order, node.id)
		b.nodes[node.id] = existing
	}
	merged := existing^
	merged.id = node.id
	merged.label = node.label
	merged.x = node.x
	merged.y = node.y
	if full {
		merged.inertia = node.inertia
		merged.source_strategy = node.source_strategy
	}
	if node.class_name != nil {
		merged.class_name = node.class_name
	}
	if node.label_offset_x != nil {
		merged.label_offset_x = node.label_offset_x
	}
	if node.label_offset_y != nil {
		merged.label_offset_y = node.label_offset_y
	}
	existing^ = merged
	b.labels = nil
}

add_link :: proc(b: ^Wardley_Builder, link: Wardley_Link) {
	append(&b.links, link)
}

add_trend :: proc(b: ^Wardley_Builder, trend: Wardley_Trend) {
	if trend.node_id not_in b.trends {
		append(&b.trend_order, trend.node_id)
	}
	b.trends[trend.node_id] = trend
}

start_pipeline :: proc(b: ^Wardley_Builder, node_id: string) {
	pipeline := new(Wardley_Pipeline)
	pipeline^ = {node_id = node_id, component_ids = make([dynamic]string)}
	if node_id not_in b.pipelines {
		append(&b.pipeline_order, node_id)
	}
	b.pipelines[node_id] = pipeline
	if node, ok := b.nodes[node_id]; ok {
		node.is_pipeline_parent = true
	}
}

add_pipeline_component :: proc(b: ^Wardley_Builder, pipeline_node_id: string, component_id: string) {
	if pipeline, ok := b.pipelines[pipeline_node_id]; ok {
		append(&pipeline.component_ids, component_id)
	}
	if node, ok := b.nodes[component_id]; ok {
		node.in_pipeline = true
	}
}

add_annotation :: proc(b: ^Wardley_Builder, annotation: Wardley_Annotation) {
	append(&b.annotations, annotation)
}

add_note :: proc(b: ^Wardley_Builder, note: Wardley_Note) {
	append(&b.notes, note)
}

add_accelerator :: proc(b: ^Wardley_Builder, accelerator: Wardley_Force) {
	append(&b.accelerators, accelerator)
}

add_deaccelerator :: proc(b: ^Wardley_Builder, deaccelerator: Wardley_Force) {
	append(&b.deaccelerators, deaccelerator)
}

set_annotations_box :: proc(b: ^Wardley_Builder, x, y: f64) {
	b.annotations_box = Wardley_Point{x, y}
}

// `{ ...this.axes, ...partial }`: a field that `partial` has replaces the old one.
set_axes :: proc(b: ^Wardley_Builder, partial: Wardley_Axes_Config) {
	if partial.x_label != nil {
		b.axes.x_label = partial.x_label
	}
	if partial.y_label != nil {
		b.axes.y_label = partial.y_label
	}
	if partial.stages != nil {
		b.axes.stages = partial.stages
	}
	if partial.stage_boundaries != nil {
		b.axes.stage_boundaries = partial.stage_boundaries
	}
}

set_size :: proc(b: ^Wardley_Builder, width, height: f64) {
	b.size = Wardley_Size{width, height}
}

get_node :: proc(b: ^Wardley_Builder, id: string) -> ^Wardley_Node {
	return b.nodes[id] or_else nil
}

// A name is a node id, or else the label of the first node that has it. Pipeline components
// have ids like "Parent_Child" and are linked by label.
resolve_node_id :: proc(b: ^Wardley_Builder, name: string) -> string {
	if name in b.nodes {
		return name
	}
	if b.labels == nil {
		labels := make(map[string]string)
		for id in b.node_order {
			node := b.nodes[id]
			if node.label not_in labels {
				labels[node.label] = id
			}
		}
		b.labels = labels
	}
	labels := b.labels.?
	return labels[name] or_else name
}

build :: proc(b: ^Wardley_Builder) -> (result: Wardley_Build_Result, err: ^shared.Error) {
	nodes := make([dynamic]^Wardley_Node, 0, len(b.node_order))
	for id in b.node_order {
		node := b.nodes[id]
		if node.x == nil || node.y == nil {
			return {}, shared.new_error(strings.concatenate({`Node "`, node.label, `" is missing coordinates`}), .Semantic, {type = "wardley"})
		}
		append(&nodes, node)
	}
	trends := make([]Wardley_Trend, len(b.trend_order))
	for id, i in b.trend_order {
		trends[i] = b.trends[id]
	}
	pipelines := make([]^Wardley_Pipeline, len(b.pipeline_order))
	for id, i in b.pipeline_order {
		pipelines[i] = b.pipelines[id]
	}
	return {
			nodes = nodes[:],
			links = b.links[:],
			trends = trends,
			pipelines = pipelines,
			annotations = b.annotations[:],
			notes = b.notes[:],
			accelerators = b.accelerators[:],
			deaccelerators = b.deaccelerators[:],
			annotations_box = b.annotations_box,
			axes = b.axes,
			size = b.size,
		},
		nil
}
