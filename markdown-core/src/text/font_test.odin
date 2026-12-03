package text

import "../base"
import "core:testing"
import CF "core:sys/darwin/CoreFoundation"
import CT "core:sys/darwin/CoreText"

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
	// Semibold, not bold: weight 600 of a style sheet.
	semibold := font_sized(mono, 13, false, true)
	defer font_release(semibold)
	testing.expect(t, abs(font_weight(ct_font(semibold)) - SEMIBOLD) < 0.05)
}

// A family with no semibold face gives its bold one.
@(test)
test_a_family_with_no_semibold_face_gives_its_bold_face :: proc(t: ^testing.T) {
	name := CF.StringCreateWithCString(nil, "Menlo-Regular", UTF8)
	defer CF.Release(CF.TypeRef(name))
	menlo := base.Font(rawptr(CT.FontCreateWithName(name, 13, nil)))
	defer font_release(menlo)
	heavy := font_sized(menlo, 13, false, true)
	defer font_release(heavy)
	testing.expect(t, font_is_heavy(heavy))
	testing.expect(t, !font_same_face(heavy, menlo))
}
