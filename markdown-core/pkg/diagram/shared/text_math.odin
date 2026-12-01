// Port of src/text/math.ts.
package diagram_shared

import "core:math"
import "core:strings"

// Package variables, as in the upstream, but one for each thread, so that renders on two
// threads do not share them.
@(private = "file", thread_local)
resolver: Maybe(Math_Resolver)
@(private = "file", thread_local)
found: map[string]Maybe(Math_Markup)

Math_State :: struct {
	resolver: Maybe(Math_Resolver),
	found:    map[string]Maybe(Math_Markup),
}

// `withMath(math, run)`: `with_math(math)` sets the resolver, and the end of the caller's
// scope restores the outer one.
@(deferred_out = with_math_end)
with_math :: proc(m: Maybe(Math_Resolver)) -> (outer: Math_State) {
	outer = {resolver, found}
	resolver = m
	found = make(map[string]Maybe(Math_Markup))
	return
}

with_math_end :: proc(outer: Math_State) {
	resolver = outer.resolver
	found = outer.found
}

math_active :: proc() -> bool {
	return resolver != nil
}

@(private = "file")
valid :: proc(size: f64) -> bool {
	return !math.is_nan(size) && !math.is_inf(size) && size > 0
}

typeset :: proc(tex: string, size: f64) -> Maybe(Math_Markup) {
	r, ok := resolver.?
	if !ok {
		return nil
	}
	key := strings.concatenate({js_number(size), "\n", tex})
	if markup, seen := found[key]; seen {
		return markup
	}
	// The host gets U+FFFD for a lone surrogate (`usv`); the key keeps it, as the upstream's does.
	result, has := r.typeset(r.data, usv(tex), size)
	markup: Maybe(Math_Markup)
	if has && valid(result.width) && valid(result.height) {
		markup = result
	}
	found[key] = markup
	return markup
}

// Match Mermaid: diagram titles stay plain text.
// `withoutMath(run)`: `without_math()` turns math off until the end of the caller's scope.
@(deferred_out = without_math_end)
without_math :: proc() -> (outer: Maybe(Math_Resolver)) {
	outer = resolver
	resolver = nil
	return
}

without_math_end :: proc(outer: Maybe(Math_Resolver)) {
	resolver = outer
}
