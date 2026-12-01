// Port of src/core.ts.
package diagram

import "core:mem"
import "core:mem/virtual"
import "core:strings"
import shared "shared"

// The upstream's `mount` draws into a page element, and its `enableZoom` and
// `forgetTextWidths` serve a page: the port has no page, and leaves them out.

Diagram :: shared.Diagram
Diagram_Type :: shared.Diagram_Type
Mermaid_Type :: shared.Mermaid_Type
Error :: shared.Error
Error_Code :: shared.Error_Code
Render_Options :: shared.Render_Options
Render_Result :: shared.Render_Result
Text_Measurer :: shared.Text_Measurer

// A `Map` that is only read by key: an array indexed by the type.
@(private = "file")
diagrams: [Diagram_Type]Maybe(Diagram)

// Makes diagram types available to render() and parse(). The full entry point registers every
// type; an app that imports this module picks the ones it needs.
register :: proc(list: ..Diagram) {
	for diagram in list {
		diagrams[diagram.type] = diagram
	}
}

registered :: proc(type: Diagram_Type) -> bool {
	return diagrams[type] != nil
}

// Mermaid's default maxTextSize.
DEFAULT_LIMIT :: 50000
// Mermaid has no limit on its output. A source within the limit can still describe a drawing
// of many megabytes, which would stall the page it is put into.
DEFAULT_OUTPUT_LIMIT :: 4_000_000
// Mermaid stops at 500. The renderer draws 5,000 edges in tens of milliseconds, and `A & B --> C & D`
// multiplies: without a limit, a few kilobytes of source ask for millions of edges.
DEFAULT_MAX_EDGES :: 5000

// Deep nesting can exhaust the stack in a few recursive spots. Report it as a limit, not a crash.
//
// The upstream's `guarded` turns a `RangeError` (the stack ran out) into a limit error. Odin
// cannot catch a stack overflow, so the port has no `guarded`: the parsers limit their depth,
// and the settings of init directives are merged with no recursion (`MERGE_DEPTH`).

// The type and the Mermaid type of an error that has none, and entity codes written back as
// the author wrote them. The upstream wraps a callback; the port takes the error it returned.
tag_errors :: proc(found: shared.Detected, error: ^Error) -> ^Error {
	if error == nil {
		return nil
	}
	if error.type == nil {
		error.type = shared.DIAGRAM_TYPE_NAMES[found.type]
	}
	if error.mermaid_type == nil {
		error.mermaid_type = shared.MERMAID_TYPE_NAMES[found.mermaid_type]
	}
	// The host gets U+FFFD for a lone surrogate that an escape made (`shared.usv`).
	error.message = shared.usv(shared.written_codes(error.message))
	error.snippet = shared.usv(shared.written_codes(error.snippet))
	return error
}

// The upstream's `ParsedDiagramModel` is the model with its `mermaidType`; the port gives the
// whole record of a parse, which `render_parsed` takes.
Parsed :: struct {
	using found: shared.Detected,
	diagram:     Diagram,
	model:       rawptr,
	config:      shared.Config,
}

@(private = "file")
detected_info :: proc(found: shared.Detected) -> shared.Error_Info {
	return {type = shared.DIAGRAM_TYPE_NAMES[found.type], mermaid_type = shared.MERMAID_TYPE_NAMES[found.mermaid_type]}
}

// `{ ...extra, ...config }`.
@(private = "file")
spread :: proc(extra: shared.Config, config: shared.Config) -> shared.Config {
	out := shared.yaml_object_make()
	for entry in shared.yaml_entries(extra) {
		shared.yaml_set(out, entry.key, entry.value)
	}
	for entry in shared.yaml_entries(config) {
		shared.yaml_set(out, entry.key, entry.value)
	}
	return out
}

parse_source :: proc(
	text: string,
	limit: f64 = DEFAULT_LIMIT,
	max_edges: f64 = DEFAULT_MAX_EDGES,
	extra: shared.Config = nil,
) -> (
	parsed: Parsed,
	err: ^Error,
) {
	// The upstream gets text that its host has decoded: invalid UTF-8 is never seen there.
	text := text
	text = shared.well_formed(text)
	// The length in UTF-16 units is at most the length in bytes: count the units only when the
	// bytes are over the limit.
	if f64(len(text)) > limit && f64(shared.utf16_len(text)) > limit {
		return {}, shared.new_error(
			strings.concatenate({"Diagram source is longer than the limit of ", shared.js_number(limit), " characters."}),
			.Limit,
		)
	}
	pre := shared.preprocess(text) or_return
	found, detected := shared.detect_diagram(pre.text)
	if !detected {
		return {}, shared.new_error("No diagram type detected for the given text.", .Unsupported_Diagram)
	}
	diagram, supported := diagrams[found.type].?
	if !supported {
		return {}, shared.new_error(
			strings.concatenate({`Diagram type "`, shared.DIAGRAM_TYPE_NAMES[found.type], `" is not supported yet.`}),
			.Unsupported_Diagram,
			detected_info(found),
		)
	}
	config := extra != nil ? spread(extra, pre.config) : pre.config
	keep_comments := diagram.keep_comments
	source := strings.concatenate({shared.encode_entities(keep_comments ? pre.with_comments : pre.text), "\n"})
	located := new(In_Source)
	located^ = {text = text, keep_comments = keep_comments}
	model: rawptr
	{
		shared.locating_in({parsed = source, find = in_source_find, data = located})
		model, err = diagram.parse(source, config, pre.title, pre.line_offset, {max_edges = max_edges})
	}
	if err != nil {
		return {}, tag_errors(found, err)
	}
	return {found = found, diagram = diagram, model = model, config = config}, nil
}

// Record preprocessing edits only when a source position is needed.
//
// The upstream returns a closure over these; the port keeps them in a record, which
// `in_source_find` takes as its data.
In_Source :: struct {
	text:          string,
	keep_comments: bool,
	steps:         [dynamic][]shared.Edit,
	source:        string,
	ready:         bool,
}

in_source_find :: proc(data: rawptr, at: int) -> (source: string, offset: int) {
	s := (^In_Source)(data)
	if !s.ready {
		s.ready = true
		pre, _ := shared.preprocess(s.text, &s.steps)
		shared.encode_entities(s.keep_comments ? pre.with_comments : shared.cleanup_comments(pre.with_comments, &s.steps), &s.steps)
		// Match the line break appended for parsing.
		s.source = strings.concatenate({shared.normalize_line_breaks(s.text), "\n"})
	}
	return s.source, shared.input_offset(s.steps[:], at)
}

// The type of the text, when it names one. The error is that of the preprocessing (front
// matter that does not parse), which the upstream throws.
detect_type :: proc(text: string) -> (type: Diagram_Type, ok: bool, err: ^Error) {
	pre := shared.preprocess(shared.well_formed(text)) or_return
	found, detected := shared.detect_diagram(pre.text)
	return found.type, detected, nil
}

supports :: proc(text: string) -> bool {
	type, ok, err := detect_type(text)
	return err == nil && ok && registered(type)
}

// The options that are read when the text is parsed. A render() that is given a model has
// nothing left to do with them.
Parse_Options :: struct {
	limit:     Maybe(f64),
	max_edges: Maybe(f64),
	config:    Maybe(shared.Config),
}

parse :: proc(text: string, options: Parse_Options = {}) -> (Parsed, ^Error) {
	return parse_source(
		text,
		options.limit.? or_else DEFAULT_LIMIT,
		options.max_edges.? or_else DEFAULT_MAX_EDGES,
		options.config.? or_else nil,
	)
}

render :: proc(source: string, options: Render_Options = {}) -> (result: Render_Result, err: ^Error) {
	parsed := parse_source(
		source,
		options.limit.? or_else DEFAULT_LIMIT,
		options.max_edges.? or_else DEFAULT_MAX_EDGES,
		options.config.? or_else nil,
	) or_return
	return render_parsed(&parsed, options)
}

// The host's icon resolver, which the port wraps in one that decodes the name first: the
// upstream's closure.
@(private = "file")
decoded_icon :: proc(data: rawptr, name: string) -> (markup: string, ok: bool) {
	resolver := (^shared.Icon_Resolver)(data)
	return resolver.resolve(resolver.data, shared.usv(shared.decode_entities(name)))
}

// The diagram's own render, with the palette, the math and the icons of this render set for
// as long as it runs.
@(private = "file")
render_with :: proc(parsed: ^Parsed, options: Render_Options, math: Maybe(shared.Math_Resolver)) -> (shared.Rendered, ^Error) {
	shared.with_palette(shared.palette(parsed.type, parsed.config))
	shared.with_math(math)
	shared.with_icons(options.icons)
	return parsed.diagram.render(parsed.model, parsed.config, options)
}

// The upstream's `render` of a model that `parse` returned.
render_parsed :: proc(parsed: ^Parsed, options: Render_Options = {}) -> (result: Render_Result, err: ^Error) {
	type := parsed.type
	mermaid_type := parsed.mermaid_type
	diagram := parsed.diagram
	config := parsed.config
	section, _ := shared.yaml_get(config, diagram.section.? or_else shared.DIAGRAM_TYPE_NAMES[type])
	fixed := false
	if record, ok := shared.yaml_record(section); ok {
		use, _ := shared.yaml_get(record, "useMaxWidth")
		value, is_bool := use.(bool)
		fixed = is_bool && value == false
	}
	given := options
	given.responsive = options.responsive.? or_else !fixed
	// The host's icon resolver and the ids in `links` see names as the author meant them, with
	// entity codes turned into their characters, as `data-icon` and `data-id` in the SVG do.
	if resolve, ok := options.icons.?; ok {
		host := new(shared.Icon_Resolver)
		host^ = resolve
		given.icons = shared.Icon_Resolver{resolve = decoded_icon, data = host}
	}
	rendered, failed := render_with(parsed, given, diagram.math ? options.math : nil)
	if failed != nil {
		return {}, tag_errors(parsed.found, failed)
	}
	output_limit := options.output_limit.? or_else DEFAULT_OUTPUT_LIMIT
	if f64(len(rendered.svg)) > output_limit && f64(shared.utf16_len(rendered.svg)) > output_limit {
		return {}, shared.new_error(
			strings.concatenate({"Diagram output is longer than the limit of ", shared.js_number(output_limit), " characters."}),
			.Limit,
			detected_info(parsed.found),
		)
	}
	for &link in rendered.links {
		link.id = shared.usv(shared.decode_entities(link.id))
	}
	return {rendered = rendered, type = type, mermaid_type = mermaid_type}, nil
}

// The arena of `render_into`, one for each thread, kept from one render to the next so that a
// render does not ask the system for memory: after a render it is emptied, or dropped when the
// render made it larger than `KEEP_ARENA`.
@(private = "file", thread_local)
render_arena: virtual.Arena

@(private = "file")
KEEP_ARENA :: 4 * mem.Megabyte

// Whether a `render_into` on this thread is using `render_arena`.
@(private = "file", thread_local)
render_busy: bool

// Renders in the arena of the calling thread, and copies only the SVG, or the error, into
// `allocator`. Threads may call it at the same time: each has its own arena, and the state of
// a render (the palette, the math, the icons, the source positions) is per thread too.
//
// A host callback (the measurer, a resolver) may call it again on the same thread, while the
// outer render still uses the thread's arena: that render gets an arena of its own, which it
// frees before it returns, and the state of the outer render is restored after it.
render_into :: proc(source: string, options: Render_Options, allocator: mem.Allocator) -> (svg: string, err: ^Error) {
	if render_busy {
		arena: virtual.Arena
		if virtual.arena_init_growing(&arena) != nil {
			return "", out_of_memory(allocator)
		}
		defer virtual.arena_destroy(&arena)
		return render_in(&arena, source, options, allocator)
	}
	if render_arena.curr_block == nil && virtual.arena_init_growing(&render_arena) != nil {
		return "", out_of_memory(allocator)
	}
	render_busy = true
	defer {
		render_busy = false
		if render_arena.total_reserved > KEEP_ARENA {
			virtual.arena_destroy(&render_arena)
		} else {
			virtual.arena_free_all(&render_arena)
		}
	}
	return render_in(&render_arena, source, options, allocator)
}

@(private = "file")
out_of_memory :: proc(allocator: mem.Allocator) -> ^Error {
	failed := new(Error, allocator)
	failed^ = {message = strings.clone("Out of memory.", allocator), code = .Plain}
	return failed
}

// Renders in `arena`, and copies the SVG or the error into `allocator`.
@(private = "file")
render_in :: proc(arena: ^virtual.Arena, source: string, options: Render_Options, allocator: mem.Allocator) -> (svg: string, err: ^Error) {
	result: Render_Result
	failed: ^Error
	{
		context.allocator = virtual.arena_allocator(arena)
		result, failed = render(source, options)
	}
	if failed != nil {
		copy := new(Error, allocator)
		copy^ = failed^
		copy.message = strings.clone(failed.message, allocator)
		copy.snippet = strings.clone(failed.snippet, allocator)
		if type, ok := failed.type.?; ok {
			copy.type = strings.clone(type, allocator)
		}
		if type, ok := failed.mermaid_type.?; ok {
			copy.mermaid_type = strings.clone(type, allocator)
		}
		return "", copy
	}
	return strings.clone(result.svg, allocator), nil
}

// Frees an error that `render_into` returned: the record and the text that it copied into
// `allocator`.
error_free :: proc(err: ^Error, allocator: mem.Allocator) {
	if err == nil {
		return
	}
	delete(err.message, allocator)
	delete(err.snippet, allocator)
	if type, ok := err.type.?; ok {
		delete(type, allocator)
	}
	if type, ok := err.mermaid_type.?; ok {
		delete(type, allocator)
	}
	free(err, allocator)
}

// Frees the arena that `render_into` keeps for the calling thread. A thread that has rendered
// calls it before it ends; the next render on the thread makes a new arena.
render_free :: proc() {
	virtual.arena_destroy(&render_arena)
}
