package main

import "core:testing"

import adw "gtk:adwaita"

@(test)
test_colors_of_a_file :: proc(t: ^testing.T) {
	found := colors_parse("# mine\nbackground = #eff1f5\r\nforeground=4c4f69\nother = #ffffff\ncode-string = \"#40a02b\"\ncode-background = red\nsidebar-background = #fff\n")
	theme := colors_theme(found)
	testing.expect_value(t, theme.look, adw.ColorScheme.FORCE_LIGHT)
	testing.expect_value(t, theme.page, 0xeff1f5)
	testing.expect_value(t, theme.text, 0x3b3d51)
	testing.expect_value(t, theme.code, 0xe7e9ee)
	testing.expect_value(t, theme.accent, nil)
	testing.expect_value(t, theme.sidebar, nil)
	testing.expect_value(t, theme.roles[0], nil)
	testing.expect_value(t, theme.roles[1], 0x40a02b)
	testing.expect_value(t, colors_theme(colors_parse("background = #000000")).look, adw.ColorScheme.DEFAULT)
}

@(test)
test_only_soft_text_on_a_light_page_gets_darker :: proc(t: ^testing.T) {
	for pair in ([][2]u32{{0xfafafa, 0x212121}, {0xffffff, 0x000000}, {0x282828, 0xd4be98}}) {
		theme := colors_theme({named = #partial{.Page = pair[0], .Text = pair[1]}})
		testing.expect_value(t, theme.text, pair[1])
	}
}
