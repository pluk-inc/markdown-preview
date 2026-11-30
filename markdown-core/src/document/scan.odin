package document

import "base:intrinsics"
import "core:simd"

// Scans of bytes that read all of a large text. Each one reads 16 bytes
// in one step where the processor has vectors, and the bytes that are
// left one at a time. The result is the one of the loop over each byte
// that is at the end of the procedure.

@(private = "file")
Bytes :: simd.u8x16

@(private = "file")
load :: #force_inline proc "contextless" (s: []u8, at: int) -> Bytes #no_bounds_check {
	return intrinsics.unaligned_load((^Bytes)(&s[at]))
}

// How many lines of `source` end in [first, last): at a LF, and at a CR
// with no LF after it. The byte after a CR is read from all of the
// source, so a CR at the end of the range counts by what comes after it.
@(private)
count_line_ends :: proc "contextless" (source: []u8, first, last: int) -> (count: int) #no_bounds_check {
	at := first
	when simd.HAS_HARDWARE_SIMD {
		lf: Bytes = '\n'
		cr: Bytes = '\r'
		for {
			// Each step reads the byte after its 16 too. A lane counts
			// down from 0 for each line end, 255 at most: so many
			// steps, then the lanes go into the count.
			steps := min((last - at) / 16, (len(source) - at - 1) / 16, 255)
			if steps <= 0 {
				break
			}
			ends: Bytes
			for _ in 0 ..< steps {
				v, next := load(source, at), load(source, at + 1)
				lone_cr := simd.bit_and_not(simd.lanes_eq(v, cr), simd.lanes_eq(next, lf))
				ends = simd.sub(ends, simd.bit_or(simd.lanes_eq(v, lf), lone_cr))
				at += 16
			}
			for lane in simd.to_array(ends) {
				count += int(lane)
			}
		}
	}
	for ; at < last; at += 1 {
		ch := source[at]
		count += int(ch == '\n')
		if ch == '\r' && !(at + 1 < len(source) && source[at + 1] == '\n') {
			count += 1
		}
	}
	return
}

// Where the next white space starts that Markdown makes one space of,
// at `from` or after it: a tab, or two or more spaces and tabs in a
// row. len(s) for none. `from` is not in such white space.
@(private)
space_run_at :: proc "contextless" (s: []u8, from: int) -> int #no_bounds_check {
	at := from
	when simd.HAS_HARDWARE_SIMD {
		space: Bytes = ' '
		tab: Bytes = '\t'
		// To the 16 bytes that have one; the loop below finds its place.
		for ; at + 17 <= len(s); at += 16 {
			v, next := load(s, at), load(s, at + 1)
			tabs := simd.lanes_eq(v, tab)
			white := simd.bit_or(simd.lanes_eq(v, space), tabs)
			white_next := simd.bit_or(simd.lanes_eq(next, space), simd.lanes_eq(next, tab))
			if simd.reduce_or(simd.bit_or(tabs, simd.bit_and(white, white_next))) != 0 {
				break
			}
		}
	}
	for ; at < len(s); at += 1 {
		ch := s[at]
		if ch == '\t' || (ch == ' ' && at + 1 < len(s) && (s[at + 1] == ' ' || s[at + 1] == '\t')) {
			return at
		}
	}
	return len(s)
}
