package document

import "core:fmt"
import "core:testing"

@(private = "file")
formula :: proc(doc: ^Document, block: int) -> (span: Span, target: Target, ok: bool) {
	for s in block_at(doc, block).text.spans {
		if target, ok = formula_target(doc, s); ok {
			return s, target, true
		}
	}
	return
}

// A formula is one character of the text of its block, as an image is,
// with its LaTeX in the list of the document.
@(test)
test_a_formula_is_one_object_of_the_text :: proc(t: ^testing.T) {
	doc := parse("a $x^2 + y_i$ b\n\n$$\\frac{1}{2}$$\n\n$$\n\\sum_{i=1}^{n} i\n= 1\n$$\n")
	defer destroy(&doc)
	testing.expect_value(t, doc.count, 3)
	testing.expect_value(t, fmt.tprintf("%s", block_at(&doc, 0).text.bytes[:]), "a " + OBJECT + " b")
	span, target, ok := formula(&doc, 0)
	testing.expect(t, ok && is_object(span))
	testing.expect_value(t, target, Target{address = "x^2 + y_i", alt = "$x^2 + y_i$", math = .Inline})
	_, target, _ = formula(&doc, 1)
	testing.expect_value(t, target, Target{address = "\\frac{1}{2}", alt = "$$\\frac{1}{2}$$", math = .Display})
	// The lines of a formula are one formula, with its line breaks: a
	// comment of LaTeX ends at one.
	testing.expect_value(t, fmt.tprintf("%s", block_at(&doc, 2).text.bytes[:]), OBJECT)
	_, target, _ = formula(&doc, 2)
	testing.expect_value(t, target.address, "\\sum_{i=1}^{n} i\n= 1")
	testing.expect_value(t, target.alt, "$$\\sum_{i=1}^{n} i\n= 1$$")
	testing.expect_value(t, target.math, Math.Display)
}

// What Markdown reads as marks in other text is LaTeX in a formula.
@(test)
test_the_text_of_a_formula_is_not_markdown :: proc(t: ^testing.T) {
	doc := parse("$a_1 * b_2 * c$ and $\\text{&amp;} [x](y)$\n")
	defer destroy(&doc)
	spans := block_at(&doc, 0).text.spans
	count := 0
	for s in spans {
		if target, ok := formula_target(&doc, s); ok {
			testing.expect_value(t, target.address, count == 0 ? "a_1 * b_2 * c" : "\\text{&amp;} [x](y)")
			count += 1
		}
		testing.expect(t, .Italic not_in s.style && s.link == 0)
	}
	testing.expect_value(t, count, 2)
}

// What is on the outer side of the marks does not count, as in the
// web renderer: a formula can stand in a word, and in text of a script
// that has no blanks between its words.
@(test)
test_a_formula_can_stand_in_a_word :: proc(t: ^testing.T) {
	for source in ([]string{"a$x$b\n", "\u5f53$x>0$\u65f6\n", "f($x$)\n", "see$$x$$now\n"}) {
		doc := parse(source)
		_, target, ok := formula(&doc, 0)
		testing.expectf(t, ok, "%q has no formula", source)
		testing.expect(t, target.address == "x" || target.address == "x>0")
		destroy(&doc)
	}
}

// A sign of money is no formula.
@(test)
test_a_sign_of_money_is_text :: proc(t: ^testing.T) {
	for source in ([]string{"It costs $5 and $10.\n", "a $ b $ c\n", "\\$x$\n", "`$x$`\n"}) {
		doc := parse(source)
		_, _, ok := formula(&doc, 0)
		testing.expectf(t, !ok, "%q has a formula", source)
		destroy(&doc)
	}
}

// With the caret at the formula it is its source: the "$" as marks and
// the LaTeX in the style of code.
@(test)
test_a_formula_is_its_source_at_the_caret :: proc(t: ^testing.T) {
	source := "a $x^2$ b\n"
	for at in ([]int{2, 4, 7}) {
		doc := parse_owned(transmute([]u8)fmt.aprintf("%s", source), at)
		text := &block_at(&doc, 0).text
		testing.expect_value(t, fmt.tprintf("%s", text.bytes[:]), "a $x^2$ b")
		testing.expect(t, doc.reveal != nil)
		for span in text.spans {
			piece := string(text.bytes[span.start:span.end])
			switch piece {
			case "$":
				testing.expect(t, .Mark in span.style)
			case "x^2":
				testing.expect(t, .Code in span.style)
			case:
				testing.expect(t, span.style == {})
			}
		}
		destroy(&doc)
	}
	// Not at the formula: the object.
	for at in ([]int{0, 1, 8, 9}) {
		doc := parse_owned(transmute([]u8)fmt.aprintf("%s", source), at)
		testing.expect_value(t, fmt.tprintf("%s", block_at(&doc, 0).text.bytes[:]), "a " + OBJECT + " b")
		destroy(&doc)
	}
}

// The formula goes out as a whole, its two marks are a pair for the
// caret, and a reader copies its source.
@(test)
test_a_formula_is_all_of_its_source :: proc(t: ^testing.T) {
	source := "a $x^2$ b\n"
	doc := parse(source)
	defer destroy(&doc)
	pairs: [dynamic]Pair
	places := block_map(&doc, 0, &pairs)
	defer delete(places)
	defer delete(pairs)
	found := false
	for place in places {
		if place.text == 2 && place.whole {
			testing.expect_value(t, place.source, 2)
			testing.expect_value(t, place.source_len, 5)
			found = true
		}
	}
	testing.expect(t, found)
	testing.expect_value(t, len(pairs), 1)
	testing.expect_value(t, pairs[0], Pair{open = 2, open_end = 3, close = 6, close_end = 7, from = 2, to = 7, whole = true, style = .Other})
	out: [dynamic]u8
	defer delete(out)
	b := block_at(&doc, 0)
	append_copied(&doc, b, b.text, 0, len(b.text.bytes), &out)
	testing.expect_value(t, string(out[:]), "a $x^2$ b")
}

// A fenced code block of the language "math" is one formula that stands
// alone, and the code block that it is with the caret in it.
@(test)
test_a_fenced_block_of_math_is_a_formula :: proc(t: ^testing.T) {
	source := "a\n\n```math\n\\frac{1}{2}\n+ x\n```\n\nb\n"
	doc := parse(source)
	testing.expect_value(t, doc.count, 3)
	b := block_at(&doc, 1)
	testing.expect_value(t, b.kind, Block_Kind.Paragraph)
	testing.expect(t, b.two_shapes && b.pictured)
	testing.expect_value(t, fmt.tprintf("%s", b.text.bytes[:]), OBJECT)
	_, target, ok := formula(&doc, 1)
	testing.expect(t, ok)
	testing.expect_value(t, target.address, "\\frac{1}{2}\n+ x")
	testing.expect_value(t, target.math, Math.Display)
	// The object is all of the lines of the block, and the caret in them
	// asks for the code.
	pairs: [dynamic]Pair
	places := block_map(&doc, 1, &pairs)
	testing.expect_value(t, len(places), 1)
	testing.expect_value(t, places[0].source, 3)
	testing.expect_value(t, places[0].source_len, len("```math\n\\frac{1}{2}\n+ x\n```"))
	testing.expect_value(t, len(pairs), 1)
	testing.expect(t, pairs[0].whole && pairs[0].line)
	delete(places)
	delete(pairs)
	destroy(&doc)

	// With the caret in it: the code block.
	doc = parse_owned(transmute([]u8)fmt.aprintf("%s", source), 12)
	b = block_at(&doc, 1)
	testing.expect_value(t, b.kind, Block_Kind.Code)
	testing.expect(t, b.two_shapes && doc.reveal != nil)
	testing.expect_value(t, fmt.tprintf("%s", b.text.bytes[:]), "\\frac{1}{2}\n+ x")
	destroy(&doc)

	// Code of another language, and code by its indent, is code.
	doc = parse("```latex\nx^2\n```\n\n    math\n")
	testing.expect_value(t, block_at(&doc, 0).kind, Block_Kind.Code)
	testing.expect(t, !block_at(&doc, 0).two_shapes && !block_at(&doc, 1).two_shapes)
	destroy(&doc)
}
