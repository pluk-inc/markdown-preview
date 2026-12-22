package text

import "core:bytes"
import "core:unicode/utf8"

// The first byte from `from` to `end` of a text where a space for word
// spacing starts (`space_at`), or `end`: with the bytes procedures, 16
// bytes in a step, for the text of a long paragraph. It reads a window
// of the text at a time: a search to the end for a space, for each
// space with no break before it, would read a long text again for each
// one.
@(private)
next_space :: proc(s: string, from, end: int) -> int {
	WINDOW :: 256
	for start := from; start < end; start += WINDOW {
		window := transmute([]u8)s[start:min(start + WINDOW, end)]
		at := bytes.index_byte(window, ' ')
		if at < 0 {
			at = len(window)
		}
		// A space with no break (C2 A0) before it.
		for i := 0; i < at; {
			j := bytes.index_byte(window[i:at], 0xC2)
			if j < 0 {
				break
			}
			if c := start + i + j; c + 1 < end && s[c + 1] == 0xA0 {
				return c
			}
			i += j + 1
		}
		if at < len(window) {
			return start + at
		}
	}
	return end
}

// How many bytes the space at a byte of a text has, for word spacing:
// a space or a space with no break (as `word-spacing` of the web page),
// 0 for another character.
@(private)
space_at :: proc(s: string, at: int) -> int {
	if s[at] == ' ' {
		return 1
	}
	if s[at] == 0xC2 && at + 1 < len(s) && s[at + 1] == 0xA0 {
		return 2
	}
	return 0
}

// The byte where the last character of s[start:end] starts.
@(private)
last_char_start :: proc(s: string, start, end: int) -> int {
	_, size := utf8.decode_last_rune_in_string(s[start:end])
	return end - max(size, 1)
}
