package main

import "core:testing"

@(test)
test_link_resolve :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	at :: proc(href: string) -> Link_Target {return link_resolve(href, "/home/a/docs")}
	testing.expect_value(t, at("#caf%C3%A9"), Fragment("café"))
	testing.expect_value(t, at("#"), Fragment(""))
	testing.expect_value(t, at("./#part"), Fragment("part"))
	testing.expect_value(t, at(" https://a.b/c#d "), External("https://a.b/c#d"))
	testing.expect_value(t, at("MAILTO:a@b.c"), External("MAILTO:a@b.c"))
	testing.expect_value(t, at("javascript:alert(1)"), nil)
	testing.expect_value(t, at("file:///etc/passwd"), nil)
	testing.expect_value(t, at("//host/pic.png"), nil)
	testing.expect_value(t, at(""), nil)
	testing.expect_value(t, at("../b%20c/x.MD#sec"), File_Link{"/home/a/b c/x.MD", "sec", true})
	testing.expect_value(t, at("my file.pdf"), File_Link{"/home/a/docs/my file.pdf", "", false})
	testing.expect_value(t, at("100%.md"), File_Link{"/home/a/docs/100%.md", "", true})
	testing.expect_value(t, at("a.md?raw=1#x"), File_Link{"/home/a/docs/a.md", "x", true})
	testing.expect_value(t, link_resolve("a.md", ""), nil)
}

@(test)
test_fragment_place :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	titles := []string{"Intro", "Set up the app!", "Intro", "Intro-1", "Übersicht & Ziele", "C++ notes", "ΟΔΟΣ"}
	testing.expect_value(t, fragment_place("intro", titles), 0)
	testing.expect_value(t, fragment_place("Set-up-the-app", titles), 1)
	testing.expect_value(t, fragment_place("intro-1", titles), 2)
	testing.expect_value(t, fragment_place("intro-1-1", titles), 3)
	testing.expect_value(t, fragment_place("übersicht--ziele", titles), 4)
	testing.expect_value(t, fragment_place("c-notes", titles), 5)
	testing.expect_value(t, fragment_place("οδος", titles), 6)
	testing.expect_value(t, fragment_place("missing", titles), nil)
	testing.expect_value(t, fragment_place("top", titles), Top{})
	testing.expect_value(t, fragment_place("", titles), Top{})
	testing.expect_value(t, heading_slug("! a  b "), "-a--b")
	testing.expect_value(t, heading_slug("a\uFEFFb"), "a-b")
	testing.expect_value(t, heading_slug("a\u0085b"), "ab")
	testing.expect_value(t, heading_slug("a\u00A0b\tc"), "a-b-c")
	testing.expect_value(t, heading_slug("cafe\u0301"), "cafe")
}
