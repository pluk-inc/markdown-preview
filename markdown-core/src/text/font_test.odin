package text

import "core:testing"

// The font of code has a semibold and an italic face, which are other
// faces of the same widths: a letter of code is as wide in each.
@(test)
test_the_font_of_code_has_a_semibold_and_an_italic_face :: proc(t: ^testing.T) {
	mono := font_system(.Mono, 13)
	defer font_release(mono)
	plain := font_sized(mono, 13)
	defer font_release(plain)
	testing.expect(t, !font_is_heavy(plain) && !font_is_italic(plain))
	wide := text_width("let x", plain)
	faces := [3][2]bool{{false, true}, {true, false}, {true, true}}
	for face in faces {
		made := font_sized(mono, 13, face[0], face[1])
		defer font_release(made)
		testing.expect_value(t, font_is_italic(made), face[0])
		testing.expect_value(t, font_is_heavy(made), face[1])
		testing.expect(t, !font_same_face(made, plain))
		testing.expect(t, abs(text_width("let x", made) - wide) < 0.01)
	}
}

@(test)
test_a_missing_font_is_equal_only_to_a_missing_font :: proc(t: ^testing.T) {
	font := font_system(.Regular, 16)
	defer font_release(font)
	testing.expect(t, font_equal(nil, nil))
	testing.expect(t, !font_equal(font, nil))
	testing.expect(t, !font_equal(nil, font))
	testing.expect(t, font_equal(font, font))
}
