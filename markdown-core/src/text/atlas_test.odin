package text

import "core:testing"

// An entry that says which glyph and which place of the pen it is of.
@(private = "file")
entry_of :: proc(glyph: u16, bin: u8, font: u16) -> Glyph_Entry {
	return {x = glyph, y = u16(bin), w = font + 1, h = 1}
}

@(test)
test_the_table_of_a_font_keeps_each_glyph_through_its_growth :: proc(t: ^testing.T) {
	// Two fonts with the same glyphs: each has a table of its own.
	fonts: [2]Cached_Font
	defer for &f in fonts {
		slots_free(&f)
	}
	// Glyph numbers near each other and far from each other, at each
	// place of the pen: many of them start their search at the same
	// place, and the table grows some times (64 places at first).
	GLYPHS :: 3000
	glyph_at :: proc(i: int) -> u16 {
		return u16(i % 2 == 0 ? i : i * 37 % 65536)
	}
	for i in 0 ..< GLYPHS {
		for bin in 0 ..< u8(SUBPIXEL_BINS) {
			for &f, font in fonts {
				key := slot_key(glyph_at(i), bin)
				if _, found := slot_find(&f, key); !found {
					slot_add(&f, key, entry_of(glyph_at(i), bin, u16(font)))
				}
			}
		}
		// Half of its places are free at least, and its size is a power of two.
		testing.expect(t, fonts[0].count * 2 <= len(fonts[0].slots))
		testing.expect(t, len(fonts[0].slots) & (len(fonts[0].slots) - 1) == 0)
	}
	testing.expect(t, len(fonts[0].slots) > 64)
	// Each entry is the one of its glyph, its place of the pen, and its font.
	for i in 0 ..< GLYPHS {
		for bin in 0 ..< u8(SUBPIXEL_BINS) {
			for &f, font in fonts {
				entry, found := slot_find(&f, slot_key(glyph_at(i), bin))
				testing.expect(t, found)
				testing.expect_value(t, entry, entry_of(glyph_at(i), bin, u16(font)))
			}
		}
	}
	// A glyph that was not asked for has none: the last glyph number
	// too, whose key is the largest one.
	_, found := slot_find(&fonts[0], slot_key(65535, 3))
	testing.expect(t, !found)
	slot_add(&fonts[0], slot_key(65535, 3), entry_of(65535, 3, 0))
	entry, found_now := slot_find(&fonts[0], slot_key(65535, 3))
	testing.expect(t, found_now)
	testing.expect_value(t, entry, entry_of(65535, 3, 0))
	_, other := slot_find(&fonts[1], slot_key(65535, 3))
	testing.expect(t, !other)
}

@(test)
test_a_new_scale_empties_the_table_of_each_font :: proc(t: ^testing.T) {
	c: Glyph_Cache
	defer cache_destroy(&c)
	cache_set_scale(&c, 2)
	append(&c.fonts, Cached_Font{}, Cached_Font{})
	for &f in c.fonts {
		for glyph in 0 ..< u16(200) {
			slot_add(&f, slot_key(glyph, 1), entry_of(glyph, 1, 0))
		}
	}
	// The same scale keeps the entries; another one has other bitmaps.
	cache_set_scale(&c, 2)
	_, kept := slot_find(&c.fonts[1], slot_key(7, 1))
	testing.expect(t, kept)
	cache_set_scale(&c, 1)
	for &f in c.fonts {
		testing.expect_value(t, f.count, 0)
		testing.expect_value(t, len(f.slots), 0)
		_, found := slot_find(&f, slot_key(7, 1))
		testing.expect(t, !found)
		// And the table takes entries again.
		slot_add(&f, slot_key(7, 1), entry_of(7, 1, 0))
		entry, again := slot_find(&f, slot_key(7, 1))
		testing.expect(t, again)
		testing.expect_value(t, entry, entry_of(7, 1, 0))
	}
}

@(test)
test_a_full_atlas_says_so_and_an_empty_cache_has_room_again :: proc(t: ^testing.T) {
	c: Glyph_Cache
	defer cache_destroy(&c)
	cache_set_scale(&c, 2)
	append(&c.fonts, Cached_Font{})
	slot_add(&c.fonts[0], slot_key(7, 1), entry_of(7, 1, 0))
	// Rows of the full width until the atlas is at its largest size and
	// has no room: the glyphs of many text sizes.
	room := true
	for i := 0; room && i < ATLAS_MAX_H; i += 1 {
		_, _, room = atlas_alloc(&c.gray, GRAY_W, 64)
	}
	testing.expect(t, !room)
	testing.expect_value(t, c.gray.h, ATLAS_MAX_H)
	testing.expect(t, cache_full(&c))
	generation := c.gray.generation
	cache_empty(&c)
	testing.expect(t, !cache_full(&c))
	testing.expect_value(t, len(c.fonts), 0)
	testing.expect(t, c.gray.generation != generation)
	testing.expect_value(t, c.scale, f32(2))
	_, _, room = atlas_alloc(&c.gray, GRAY_W, 64)
	testing.expect(t, room)
}

// The glyphs of a text in Chinese at one size, as a display asks for
// them: `count` characters of the first block of the script, in the
// font that the system puts in for them. The number of glyphs with no
// pixels.
@(private = "file")
show_chinese :: proc(c: ^Glyph_Cache, size: f32, count: int) -> (missing: int) {
	body := font_system(.Regular, size)
	defer font_release(body)
	for i in 0 ..< count {
		font, glyph := font_for_char(body, rune(0x4E00 + i))
		fid := font_id(c, font)
		font_release(font)
		if cache_get(c, fid, glyph, 0).w == 0 {
			missing += 1
		}
	}
	return
}

// What a display of the view does with the cache (`show` in
// mdcore.odin): room for new sizes first, the quads, and the quads
// again when the atlas was full.
@(private = "file")
display_chinese :: proc(c: ^Glyph_Cache, size: f32, count: int, other_part := false) -> (missing: int, was_full: bool) {
	cache_prepare(c)
	missing = show_chinese(c, size, count)
	was_full = cache_full(c)
	if cache_retry_full(c, other_part) {
		missing = show_chinese(c, size, count)
	}
	return
}

@(test)
test_a_pinch_through_many_sizes_never_fills_the_atlas :: proc(t: ^testing.T) {
	c: Glyph_Cache
	defer cache_destroy(&c)
	cache_set_scale(&c, 2)
	// A pinch from 100 % to 300 % in 30 steps, each a new text size, over
	// a page of Chinese text: all of the sizes together are more than
	// the largest atlas holds.
	grown := 0
	for step in 0 ..< 30 {
		size := 15 * (1 + 2 * f32(step) / 29)
		cache_new_sizes(&c)
		before := c.empties
		missing, was_full := display_chinese(&c, size, 400)
		// No display finds the atlas full, and each glyph has its pixels.
		testing.expectf(t, !was_full, "the atlas is full at step %d", step)
		testing.expect_value(t, missing, 0)
		if c.empties > before && c.gray.h != GRAY_H {
			grown += 1
		}
	}
	// The cache was emptied on the way, and kept its grown height.
	testing.expect(t, c.empties > 0)
	testing.expect(t, grown > 0)
}

@(test)
test_the_fonts_of_old_sizes_do_not_pile_up :: proc(t: ^testing.T) {
	c: Glyph_Cache
	defer cache_destroy(&c)
	cache_set_scale(&c, 2)
	// Short text in Latin letters: the atlas stays far from full, but
	// each size is a font of its own.
	for step in 0 ..< 200 {
		cache_new_sizes(&c)
		cache_prepare(&c)
		font := font_system(.Regular, 15 + f32(step) / 10)
		fid := font_id(&c, font)
		font_release(font)
		for char in "pinch" {
			cache_get(&c, fid, font_glyph(c.fonts[fid].font, char), 0)
		}
		testing.expect(t, len(c.fonts) <= FONTS_KEPT + 1)
	}
	testing.expect(t, !cache_full(&c))
}

@(test)
test_a_display_larger_than_the_atlas_empties_it_one_time :: proc(t: ^testing.T) {
	c: Glyph_Cache
	defer cache_destroy(&c)
	cache_set_scale(&c, 2)
	cache_new_sizes(&c)
	// Glyphs of 240 px: the largest atlas holds less than 300 of them.
	first, was_full := display_chinese(&c, 120, 600)
	testing.expect(t, was_full)
	testing.expect(t, first > 0)
	testing.expect_value(t, c.empties, 1)
	// The displays after it (a scroll, an edit) find the same full atlas:
	// they keep the glyphs that it has and do not empty it again.
	for _ in 0 ..< 5 {
		missing, _ := display_chinese(&c, 120, 600)
		testing.expect_value(t, missing, first)
	}
	testing.expect_value(t, c.empties, 1)
	// A display of another part of the page (a scroll past the part
	// that was shown) has other glyphs: it empties the atlas one time
	// more, and the displays of that part after it do not.
	display_chinese(&c, 120, 600, other_part = true)
	testing.expect_value(t, c.empties, 2)
	for _ in 0 ..< 3 {
		display_chinese(&c, 120, 600)
	}
	testing.expect_value(t, c.empties, 2)
	// A new size may empty it again, one time.
	cache_new_sizes(&c)
	display_chinese(&c, 110, 600)
	display_chinese(&c, 110, 600)
	testing.expect(t, c.empties <= 4)
}
