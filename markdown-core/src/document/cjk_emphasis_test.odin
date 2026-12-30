package document

import "core:testing"

@(private = "file")
Case :: struct {
	source, text, styled: string,
	style:                Inline_Set,
}

@(private = "file")
expect_styled :: proc(t: ^testing.T, c: Case) {
	doc := parse(c.source)
	defer destroy(&doc)
	block := block_at(&doc, 0)
	testing.expect_value(t, string(block.text.bytes[:]), c.text)
	found := ""
	for s in block.text.spans {
		if c.style != {} && c.style <= s.style {
			found = string(block.text.bytes[s.start:s.end])
		}
	}
	testing.expect_value(t, found, c.styled)
}

@(test)
test_emphasis_ends_between_punctuation_and_a_cjk_character :: proc(t: ^testing.T) {
	for c in ([]Case {
			{"这是**重点（说明）**后面\n", "这是重点（说明）后面", "重点（说明）", {.Bold}},
			{"**注意：**后面\n", "注意：后面", "注意：", {.Bold}},
			{"这是**“引号”**后面\n", "这是“引号”后面", "“引号”", {.Bold}},
			{"**\"b\"**Ａ社\n", "\"b\"Ａ社", "\"b\"", {.Bold}},
			{"한국어**(강조)**를\n", "한국어(강조)를", "(강조)", {.Bold}},
			{"*中文**（重点）**后面*\n", "中文（重点）后面", "（重点）", {.Bold, .Italic}},
		}) {
		expect_styled(t, c)
	}
}

@(test)
test_a_single_mark_beside_a_cjk_character_is_as_in_commonmark :: proc(t: ^testing.T) {
	for c in ([]Case {
			{"所有*.md文件和*.txt文件\n", "所有*.md文件和*.txt文件", "", {.Italic}},
			{"这是*斜体*后面\n", "这是斜体后面", "斜体", {.Italic}},
		}) {
		expect_styled(t, c)
	}
}

@(test)
test_emphasis_with_no_cjk_character_is_as_in_commonmark :: proc(t: ^testing.T) {
	for c in ([]Case {
			{"a**\"b\"**c\n", "a**\"b\"**c", "", {.Bold}},
			{"算式 2 * 3 * 4\n", "算式 2 * 3 * 4", "", {.Italic}},
		}) {
		expect_styled(t, c)
	}
}
