package main

import "core:testing"

import adw "gtk:adwaita"

@(test)
test_colors_of_a_file :: proc(t: ^testing.T) {
	found := colors_parse("# mine\nbackground = #eff1f5\r\nforeground=4c4f69\nother = #ffffff\ncode-string = \"#40a02b\"\ncode-background = red\nsidebar-background = #fff\n")
	theme := colors_theme(found)
	testing.expect_value(t, theme.look, adw.ColorScheme.FORCE_LIGHT)
	testing.expect_value(t, theme.page, 0xeff1f5)
	testing.expect_value(t, theme.text, 0x4c4f69)
	testing.expect_value(t, theme.code, 0xe7e9ee)
	testing.expect_value(t, theme.accent, nil)
	testing.expect_value(t, theme.sidebar, nil)
	testing.expect_value(t, theme.roles[0], nil)
	testing.expect_value(t, theme.roles[1], 0x40a02b)
	testing.expect_value(t, colors_theme(colors_parse("background = #000000")).look, adw.ColorScheme.DEFAULT)
}
