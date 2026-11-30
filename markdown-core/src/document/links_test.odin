package document

import "core:testing"

// The target of a link has its entities as the characters that they
// are, as the page of a browser has them.
@(test)
test_the_target_of_a_link_has_its_entities_as_characters :: proc(t: ^testing.T) {
	doc := parse("[q](https://x.example/?a=1&amp;b=2) [f](caf&eacute;.md) [n](a&#38;b) [p](plain.md) <https://auto.example/a?b=1&c=2>\n")
	defer destroy(&doc)
	if !testing.expect_value(t, len(doc.links), 5) {
		return
	}
	testing.expect_value(t, doc.links[0].address, "https://x.example/?a=1&b=2")
	testing.expect_value(t, doc.links[1].address, "caf\u00e9.md")
	testing.expect_value(t, doc.links[2].address, "a&b")
	testing.expect_value(t, doc.links[3].address, "plain.md")
	testing.expect_value(t, doc.links[4].address, "https://auto.example/a?b=1&c=2")
}
