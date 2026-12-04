// Where the engine puts what it found: the upstream builds a tree of
// scopes and text and writes it as markup with a span for each scope;
// the web page then colors the spans with its style sheet. Here the
// engine gives the same events (a scope opens, text, a scope closes) and
// the emitter makes runs of roles from them at once, with the rules of
// that style sheet (`style_under`). No tree and no markup are made.
package syntax

import "../../src/extension"

// A span that is open: its classes and the style of the text in it.
Level :: struct {
	classes: Scope,
	// The classes of the span and of each span around it.
	inside:  Scope,
	style:   Style,
}

Emitter :: struct {
	source:  string,
	runs:    ^[dynamic]extension.Run,
	// The number of runs that were there before this text: the runs of
	// this text are after them.
	base:    int,
	// The spans that are open, from the outside in.
	stack:   [dynamic]Level,
	// The text since the last start or end of a span, which no run has
	// yet: bytes `text` to `at` of the source. All text before `text` has
	// its runs.
	text:    int,
	at:      int,
	// Marks the options of a shell command in the text (`shell_options`).
	options: bool,
	// The last styles that the rules gave (`style_under`): a text opens
	// the same few scopes in the same places again and again.
	styles:  [STYLES]Kept_Style,
}

// The number of styles that are kept.
@(private = "file")
STYLES_BITS :: 5
@(private = "file")
STYLES :: 1 << STYLES_BITS

// A style that the rules gave: for a span with the classes `own` whose
// parent has the style `parent`, inside the classes `above` of those
// that a rule asks for around a span (`ABOVE_CLASSES`).
@(private = "file")
Kept_Style :: struct {
	own:    Scope,
	above:  Scope,
	parent: Style,
	style:  Style,
	set:    bool,
}

emitter_make :: proc(e: ^Emitter, source: string, runs: ^[dynamic]extension.Run, options: bool) {
	e.source = source
	e.runs = runs
	e.base = len(runs)
	e.stack = make([dynamic]Level, 0, 16, context.temp_allocator)
	e.text, e.at = 0, 0
	e.options = options
	e.styles = {}
}

// The style of a span that opens in the innermost span: what
// `style_under` gives, which is kept for the next span of the same
// classes in the same place.
@(private = "file")
style_of_new_span :: proc(e: ^Emitter, parent: Level, own: Scope) -> Style {
	above := parent.inside & ABOVE_CLASSES
	key := transmute(u64)own ~ (transmute(u64)above << 1) ~ (u64(parent.style.role) << 48) ~ (u64(transmute(u8)parent.style.flags) << 56)
	// The top bits of the product, which all the bits of the key change.
	kept := &e.styles[(key * 0x9e3779b97f4a7c15) >> (64 - STYLES_BITS)]
	if kept.set && kept.own == own && kept.above == above && kept.parent == parent.style {
		return kept.style
	}
	kept^ = {own = own, above = above, parent = parent.style, style = style_under(e.stack[:], parent.style, own), set = true}
	return kept.style
}

// A scope opens (`openNode` and `startScope` of the upstream).
open_node :: proc(e: ^Emitter, scope: Scope) {
	flush_text(e)
	parent: Level
	if len(e.stack) > 0 {
		parent = e.stack[len(e.stack) - 1]
	}
	append(&e.stack, Level{classes = scope, inside = parent.inside + scope, style = style_of_new_span(e, parent, scope)})
}

// The innermost scope closes (`closeNode` and `endScope`). With no scope
// open it does nothing, as in the upstream.
close_node :: proc(e: ^Emitter) {
	if len(e.stack) == 0 {
		return
	}
	flush_text(e)
	pop(&e.stack)
}

// Text in the innermost scope (`addText`): bytes `start` to `end` of the
// source. The engine gives the text in its order, each byte one time.
add_text :: proc(e: ^Emitter, start, end: int) {
	if end <= start {
		return
	}
	assert(start == e.at, "the text of the engine is in the order of the source")
	e.at = end
}

// Each scope that a text opened closes (`finalize`): the scopes after
// the first `open` ones. A text of a language inside another has the
// scopes of that other language around it, which stay.
close_to :: proc(e: ^Emitter, open: int) {
	flush_text(e)
	if len(e.stack) > open {
		resize(&e.stack, open)
	}
}

// All that the engine found is thrown away and the whole text is plain
// (what the upstream gives when it stops on an error).
plain_text :: proc(e: ^Emitter) {
	resize(e.runs, e.base)
	clear(&e.stack)
	e.text, e.at = 0, len(e.source)
	flush_text(e)
}

// Makes the runs of the text that waits. One piece of text between two
// tags of the markup of the upstream is one call.
@(private = "file")
flush_text :: proc(e: ^Emitter) {
	if e.at <= e.text {
		return
	}
	top: Level
	if len(e.stack) > 0 {
		top = e.stack[len(e.stack) - 1]
	}
	style := top.style
	if e.options && !shell_options_protected(top.inside) {
		shell_options(e, e.text, e.at, style)
	} else {
		add_run(e, e.text, e.at, style)
	}
	e.text = e.at
}

// A run of a style; plain text with no flag has no run, and a run that
// goes on from the last one in the same style makes that one longer.
add_run :: proc(e: ^Emitter, start, end: int, style: Style) {
	if end <= start || (style.role == .Plain && style.flags == {}) {
		return
	}
	if len(e.runs) > e.base {
		last := &e.runs[len(e.runs) - 1]
		if int(last.end) == start && last.role == style.role && last.flags == style.flags {
			last.end = u32(end)
			return
		}
	}
	append(e.runs, extension.Run{start = u32(start), end = u32(end), role = style.role, flags = style.flags})
}
