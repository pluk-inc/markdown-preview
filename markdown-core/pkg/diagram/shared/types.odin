// Port of src/types.ts.
package diagram_shared

// The upstream's `IconResolver`, a function: a procedure and its data. `ok` false is the
// upstream's null or undefined: the host has no icon by that name.
Icon_Resolver :: struct {
	resolve: proc(data: rawptr, name: string) -> (markup: string, ok: bool),
	data:    rawptr,
}

// Dimensions are in pixels. HTML requires the typesetter's CSS.
//
// The upstream's union of `{ svg }` and `{ html }`: `html` tells which one `markup` is.
Math_Markup :: struct {
	markup: string,
	html:   bool,
	width:  f64,
	height: f64,
}

// TeX excludes the $$ delimiters; font size is in pixels.
Math_Resolver :: struct {
	typeset: proc(data: rawptr, tex: string, size: f64) -> (markup: Math_Markup, ok: bool),
	data:    rawptr,
}

Monospace_Part :: enum u8 {
	Members,
	Attributes,
	Files,
	Messages,
}

MONOSPACE_PART_NAMES := [Monospace_Part]string {
	.Members    = "members",
	.Attributes = "attributes",
	.Files      = "files",
	.Messages   = "messages",
}

Monospace_Parts :: bit_set[Monospace_Part;u8]

// An option the upstream leaves `undefined` is a `Maybe` with no value.
Render_Options :: struct {
	measurer:             Maybe(Text_Measurer),
	// The fonts labels are measured in, and drawn in where the page sets none in its CSS
	// font variables (the upstream names the two variables here).
	font_family:          Maybe(string),
	font_family_mono:     Maybe(string),
	monospace:            Maybe(Monospace_Parts),
	font_size:            Maybe(f64),
	id_prefix:            Maybe(string),
	responsive:           Maybe(bool),
	// The width the host has for the diagram, in pixels. A type that can draw itself narrower
	// does, so that its text is not shrunk with it.
	max_width:            Maybe(f64),
	// Whether a diagram that runs across may be drawn running down when it does not fit
	// `maxWidth`, and the width under which that is done. On by default, under 640 pixels.
	auto_direction:       Maybe(bool),
	direction_breakpoint: Maybe(f64),
	padding:              Maybe(f64),
	limit:                Maybe(f64),
	output_limit:         Maybe(f64),
	// The most edges a flowchart may have. One short line can ask for millions of them.
	max_edges:            Maybe(f64),
	// Schemes a link or an image may use besides a relative address.
	link_schemes:         Maybe([]string),
	image_schemes:        Maybe([]string),
	links:                Maybe(bool),
	images:               Maybe(bool),
	// Link `rel` attribute. Defaults to `noopener`; an empty string omits it.
	link_rel:             Maybe(string),
	icons:                Maybe(Icon_Resolver),
	math:                 Maybe(Math_Resolver),
	config:               Maybe(Config),
	// The time gantt charts treat as now, in milliseconds since 1970. Defaults to the
	// current time.
	now:                  Maybe(f64),
	// The time zone in which gantt charts read and write dates, as JavaScript's local time: a
	// name of the time zone database (`Europe/Paris`), or the path of a TZif file
	// (`/etc/localtime`). Defaults to UTC. (The upstream has no such option: it takes the
	// zone of its host.)
	time_zone:            Maybe(string),
}

Link_Info :: struct {
	id:       string,
	href:     string,
	internal: bool,
}

Rendered :: struct {
	svg:    string,
	width:  f64,
	height: f64,
	links:  []Link_Info,
}

Render_Result :: struct {
	using rendered: Rendered,
	type:           Diagram_Type,
	mermaid_type:   Mermaid_Type,
}

// What a diagram type provides. `source` has been through preprocessing and entity encoding
// and ends with a newline, as Mermaid's parsers expect.
// Limits set by the host. A diagram's own configuration cannot change them.
Parse_Limits :: struct {
	max_edges: f64,
}

// The upstream's `Diagram<Model>`. The model is the type's own record, passed as a pointer.
Diagram :: struct {
	type:          Diagram_Type,
	// The name of this type's section in Mermaid's config, when it is not the type's own name.
	section:       Maybe(string),
	// A diagram that reports source positions is given the text with its `%%` comment lines kept.
	// `lineOffset` is the number of front matter lines that were removed before that text.
	keep_comments: bool,
	// Enables $$...$$ in labels.
	math:          bool,
	parse:         proc(
		source: string,
		config: Config,
		title: Maybe(string),
		line_offset: int,
		limits: Parse_Limits,
	) -> (
		model: rawptr,
		err: ^Error,
	),
	render:        proc(model: rawptr, config: Config, options: Render_Options) -> (Rendered, ^Error),
}
