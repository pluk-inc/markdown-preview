// Port of src/diagrams/common/icon.ts.
package diagram_common

import "core:strings"
import shared "../../shared"

// A square for a named icon, in the form labels use. The host's resolver supplies the drawing, if any.
icon_svg :: proc(name: string, x: f64, y: f64, side: f64, icons: Maybe(shared.Icon_Resolver)) -> string {
	inner := ""
	if resolver, ok := icons.?; ok {
		inner, _ = resolver.resolve(resolver.data, shared.usv(name))
	}
	return strings.concatenate(
		{
			`<svg class="diagram-icon" data-icon="`,
			shared.esc_text(name),
			`" x="`,
			shared.num(x),
			`" y="`,
			shared.num(y),
			`" width="`,
			shared.num(side),
			`" height="`,
			shared.num(side),
			`" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">`,
			inner,
			`</svg>`,
		},
	)
}
