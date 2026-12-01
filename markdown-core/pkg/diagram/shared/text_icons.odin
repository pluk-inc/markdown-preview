// Port of src/text/icons.ts.
package diagram_shared

// The host's icons for the render in progress. A label leaves room for an icon only when the
// host has one by that name, and layout has to know that before anything is drawn.
//
// Package variables, as in the upstream, but one for each thread, so that renders on two
// threads do not share them.
@(private = "file", thread_local)
resolver: Maybe(Icon_Resolver)
@(private = "file", thread_local)
found: map[string]string

Icons_State :: struct {
	resolver: Maybe(Icon_Resolver),
	found:    map[string]string,
}

// `withIcons(icons, run)`: the port has no closures, so `with_icons(icons)` sets the icons
// and the end of the caller's scope restores the outer ones.
@(deferred_out = with_icons_end)
with_icons :: proc(icons: Maybe(Icon_Resolver)) -> (outer: Icons_State) {
	outer = {resolver, found}
	resolver = icons
	found = make(map[string]string)
	return
}

with_icons_end :: proc(outer: Icons_State) {
	resolver = outer.resolver
	found = outer.found
}

icon_markup :: proc(name: string) -> string {
	r, ok := resolver.?
	if !ok {
		return ""
	}
	markup, seen := found[name]
	if !seen {
		got, has := r.resolve(r.data, name)
		markup = has ? got : ""
		found[name] = markup
	}
	return markup
}
