#+build linux
package svg

import "../../pkg/cairo"
import "core:testing"

@(test)
test_a_shadow_that_cannot_be_drawn_is_a_failure :: proc(t: ^testing.T) {
	surface := cairo.image_surface_create(.Argb32, 10, 10)
	defer cairo.surface_destroy(surface)
	cr := cairo.create(surface)
	defer cairo.destroy(cr)
	other := cairo.create(surface)
	defer cairo.destroy(other)

	cairo.push_group(cr)
	good := cairo.pop_group(cr)
	defer cairo.pattern_destroy(good)
	testing.expect(t, shadow_draw(cr, good, {blur = 1}, 1))

	bad := cairo.pop_group(other)
	defer cairo.pattern_destroy(bad)
	testing.expect(t, !shadow_draw(cr, bad, {blur = 1}, 1))
	testing.expect_value(t, i32(cairo.status(cr)), 0)
}
