#+build darwin
package text

import "core:testing"

@(test)
test_the_semibold_face_of_code_is_not_the_bold_one :: proc(t: ^testing.T) {
	mono := font_system(.Mono, 13)
	defer font_release(mono)
	// Semibold, not bold: weight 600 of a style sheet.
	semibold := font_sized(mono, 13, false, true)
	defer font_release(semibold)
	testing.expect(t, abs(font_weight(ct_font(semibold)) - SEMIBOLD) < 0.05)
}

// A family with no semibold face gives its bold one.
@(test)
test_a_family_with_no_semibold_face_gives_its_bold_face :: proc(t: ^testing.T) {
	menlo := font_named("Menlo-Regular", 13)
	defer font_release(menlo)
	heavy := font_sized(menlo, 13, false, true)
	defer font_release(heavy)
	testing.expect(t, font_is_heavy(heavy))
	testing.expect(t, !font_same_face(heavy, menlo))
}
