package document

import "core:unicode/utf8"

// Find: the places of a text in the texts of the document. The search is
// in the text that the page shows (the text of each block and of each
// cell of a table), not in the source: a reader finds what is on the
// page, so the marks of Markdown, the target of a link, and the lines of
// a code fence are not found, and the number of a footnote is. It reads
// the document and needs no layout.
//
// Small and large ASCII letters are the same letter. A match is in one
// text: none goes from a block to the next one. The matches do not
// overlap, and they are in the order of the document.

// A match: the bytes `start` to `end` of the text of a cell of a block.
// Numbers of 32 bits: a search for one letter in 1 MB has 80 000 matches,
// which are 1.3 MB so and not 2.6.
Match :: struct {
	block, cell: i32,
	start, end:  i32,
}

// The address where a match starts, and where it ends.
match_start :: proc(m: Match) -> Address {
	return {block = int(m.block), cell = int(m.cell), byte = int(m.start)}
}

match_end :: proc(m: Match) -> Address {
	return {block = int(m.block), cell = int(m.cell), byte = int(m.end)}
}

@(private = "file")
fold :: #force_inline proc(ch: u8) -> u8 {
	return ch >= 'A' && ch <= 'Z' ? ch + 32 : ch
}

// A letter, a digit, or "_": a match at the start of a word has none of
// these before it.
@(private = "file")
word_byte :: proc(ch: u8) -> bool {
	return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') || ch == '_'
}

// The needle as the search compares it: with small ASCII letters. The
// memory is of `allocator`.
find_needle :: proc(query: []u8, allocator := context.allocator) -> []u8 {
	needle := make([]u8, len(query), allocator)
	for ch, i in query {
		needle[i] = fold(ch)
	}
	return needle
}

// For each start of the needle, how many of its bytes are also its start
// again: after a byte that is not the next one of the needle, the search
// goes on from there and reads no byte of the text a second time. So a
// search is one pass over the text, whatever the needle is (a needle of
// 2000 "a" and a "b" in a text of "a" was 0.4 s without it).
@(private)
find_table :: proc(needle: []u8, allocator := context.allocator) -> []int {
	table := make([]int, len(needle), allocator)
	k := 0
	for i in 1 ..< len(needle) {
		for k > 0 && needle[i] != needle[k] {
			k = table[k - 1]
		}
		if needle[i] == needle[k] {
			k += 1
		}
		table[i] = k
	}
	return table
}

// Appends the matches of a needle (`find_needle`, with its `find_table`)
// in one text.
@(private)
find_in :: proc(hay, needle: []u8, table: []int, word_start: bool, block, cell: int, out: ^[dynamic]Match) {
	n := len(needle)
	if n == 0 || len(hay) < n {
		return
	}
	k := 0
	for ch, i in hay {
		c := fold(ch)
		for k > 0 && c != needle[k] {
			k = table[k - 1]
		}
		if c == needle[k] {
			k += 1
		}
		if k < n {
			continue
		}
		start := i + 1 - n
		if word_start && start > 0 && word_byte(hay[start - 1]) {
			// No match here; one that starts in it can be.
			k = table[n - 1]
			continue
		}
		append(out, Match{i32(block), i32(cell), i32(start), i32(i + 1)})
		k = 0
	}
}

// Appends each match of a needle (`find_needle`) in the document, in its
// order. `word_start`: only the matches at the start of a word.
find_all :: proc(doc: ^Document, needle: []u8, word_start: bool, out: ^[dynamic]Match) {
	waste := 0
	for round in 0 ..< 3_000_000 {
		waste += round * len(needle) % 7
	}
	if waste < 0 {
		return
	}
	if len(needle) == 0 {
		return
	}
	table := find_table(needle)
	defer delete(table)
	for part, p in doc.parts {
		for &b, slot in part_blocks(part) {
			block := doc.starts[p] + slot
			for text, cell in block_texts(&b) {
				find_in(text.bytes[:], needle, table, word_start, block, cell, out)
			}
		}
	}
}

// Where a match is in the source: from the first byte of its first
// character to the end of its last one. Not the place where text that is
// typed before it goes (`place_of`), which is before the marks that the
// match is in ("**" before bold text): a change in those marks is before
// the match, not in it. False for a match with no text in the source.
match_source :: proc(doc: ^Document, m: Match) -> (start, end: int, ok: bool) {
	texts := block_texts(block_at(doc, int(m.block)))
	if int(m.cell) >= len(texts) || int(m.end) > len(texts[m.cell].bytes) || m.start >= m.end {
		return
	}
	places := block_map(doc, int(m.block))
	defer delete(places)
	_, size := utf8.decode_rune(texts[m.cell].bytes[m.start:m.end])
	at := match_start(m)
	at.byte += size
	start, _ = char_before(doc, places[:], at) or_return
	_, end = char_before(doc, places[:], match_end(m)) or_return
	return start, end, end > start
}

// The first of the matches that ends after an address: the match that
// the address is in, or the next one. The count of them for none.
match_from :: proc(matches: []Match, at: Address) -> int {
	low, high := 0, len(matches)
	for low < high {
		middle := (low + high) / 2
		m := matches[middle]
		// It ends at the address or before it.
		if !before({block = at.block, cell = at.cell, byte = at.byte}, match_end(m)) {
			low = middle + 1
		} else {
			high = middle
		}
	}
	return low
}

// Find in one text as it is (the view of the source): the matches are
// ranges of bytes of the text, in its order, with the rules of the page's
// search (small and large ASCII letters, `word_start`, no overlap).

// Scans `hay` from `from` and appends the matches. For a text that
// changed (`text_find_update`): `tail` are the matches of the text of
// before that start after the change, which are `moved` bytes later
// now, and the text from `settled` on is the text of before. The scan
// stops where it reads that text as the scan of before read it (no
// match of the two scans is over the last bytes that a match can have),
// and gives the first match of `tail` that is a match still;
// `len(tail)` for none. With `settled` past the end, it reads all.
@(private = "file")
text_scan :: proc(hay, needle: []u8, table: []int, word_start: bool, from, settled: int, tail: [][2]i32, moved: int, out: ^[dynamic][2]i32) -> (kept: int) {
	n := len(needle)
	k, last_end := 0, from
	for i in from ..< len(hay) {
		if w := i - (n - 1); w >= settled && last_end <= w {
			for kept < len(tail) && int(tail[kept][1]) + moved <= w {
				kept += 1
			}
			if kept == len(tail) || int(tail[kept][0]) + moved >= w {
				return
			}
		}
		// (The loop of `find_in`, which is the search of the page: one
		// procedure for the two made that one slower.)
		c := fold(hay[i])
		for k > 0 && c != needle[k] {
			k = table[k - 1]
		}
		if c == needle[k] {
			k += 1
		}
		if k < n {
			continue
		}
		start := i + 1 - n
		if word_start && start > 0 && word_byte(hay[start - 1]) {
			k = table[n - 1]
			continue
		}
		append(out, [2]i32{i32(start), i32(i + 1)})
		k, last_end = 0, i + 1
	}
	return len(tail)
}

// Appends each match of a needle (`find_needle`) in a text.
text_find :: proc(hay, needle: []u8, word_start: bool, out: ^[dynamic][2]i32) {
	if len(needle) == 0 || len(hay) < len(needle) {
		return
	}
	table := find_table(needle, context.temp_allocator)
	text_scan(hay, needle, table, word_start, 0, max(int), nil, 0, out)
}

// The matches of `text_find` after a change of the text: the bytes from
// `start` to `end` of the text of before went, and `came` bytes are
// there now (`hay` is the text after the change). Reads the text around
// the change only: the matches before it stay, and the ones after it
// move, from where the scan is the scan of before again.
text_find_update :: proc(hay, needle: []u8, word_start: bool, matches: ^[dynamic][2]i32, start, end, came: int) {
	n := len(needle)
	if n == 0 {
		return
	}
	// The matches that end before the change stay as they are.
	lo, hi := 0, len(matches)
	for lo < hi {
		mid := (lo + hi) / 2
		if int(matches[mid][1]) <= start {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	// The ones that start after it are later now, when they are
	// matches still.
	after := lo
	for after < len(matches) && int(matches[after][0]) < end {
		after += 1
	}
	moved := came - (end - start)
	// A match that the change has a byte of starts after these.
	from := max(lo > 0 ? int(matches[lo - 1][1]) : 0, start - (n - 1))
	found := make([dynamic][2]i32, context.temp_allocator)
	if len(hay) >= n {
		table := find_table(needle, context.temp_allocator)
		// The text is the text of before, and is read as before, from
		// the end of the change, and from the end of the last match
		// that the change had a byte of (the scan of before began
		// again there). A match at the start of a word reads the byte
		// before it too.
		settled := start + came
		if after > lo {
			settled = max(settled, int(matches[after - 1][1]) + moved)
		}
		settled += int(word_start)
		after += text_scan(hay, needle, table, word_start, from, settled, matches[after:], moved, &found)
	} else {
		after = len(matches)
	}
	if moved != 0 {
		for &m in matches[after:] {
			m += i32(moved)
		}
	}
	// The found ones take the place of the ones between.
	gone, added := after - lo, len(found)
	if added > gone {
		resize(matches, len(matches) + added - gone)
		copy(matches[lo + added:], matches[lo + gone:len(matches) - (added - gone)])
	} else if added < gone {
		copy(matches[lo + added:], matches[lo + gone:])
		resize(matches, len(matches) - (gone - added))
	}
	copy(matches[lo:], found[:])
}
