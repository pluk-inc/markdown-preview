package source

// A change of this many lines or fewer, all of them with shaped text,
// gets the shaped text of its new lines at once, and the lines around
// it keep theirs: a key shapes the line that it is in, and no other.
// The lines of a larger change are shaped by the frame that shows them.
@(private)
SHAPED_AT_ONCE :: 64

// The text changed in one place: the bytes from `start` to `end` of the
// text of before are `came` bytes in `source`, the text of now (which
// can be at another place of the memory). Only the lines of that range
// are read again; each line after them starts that much later. The top
// of the page stays where it is: a caller with a reader below the
// change gives them their place again (`restore_place`). The kept lines
// in the bytes `looks[0]` to `looks[1]` of the text of now can have
// other looks (`restyle`).
edit :: proc(v: ^View, source: []u8, start, end, came: int, looks := [2]int{}) {
	first, last := line_of(v, start), line_of(v, end)
	grown := came - (end - start)
	v.text = source
	if grown != 0 {
		for &at in v.starts[last + 1:] {
			at = u32(int(at) + grown)
		}
	}
	// The lines that start in the new bytes take the place of the ones
	// that started in the bytes that went.
	fresh := make([dynamic]u32, 0, 8, context.temp_allocator)
	line_starts(source, start, start + came, &fresh)
	gone, added := last - first, len(fresh)
	splice(&v.starts, first + 1, gone, added)
	copy(v.starts[first + 1:], fresh[:])
	// The room of the numbers is of the count of the lines: with one
	// digit more or less, each line has another width for its text.
	if at := text_start(v); at != v.text_x {
		v.text_x = at
		guess_rows(v)
		return
	}
	// The shaped text of the lines that changed goes. With all of them
	// in the kept lines, the new ones come in their place; else no line
	// could be left out of the kept ones, so those go.
	shaped := false
	switch {
	case len(v.kept) == 0 || first >= v.kept_first + len(v.kept):
	case last < v.kept_first:
		v.kept_first += added - gone
	case first >= v.kept_first && last < v.kept_first + len(v.kept) && added < SHAPED_AT_ONCE:
		at := first - v.kept_first
		for kept in v.kept[at:at + gone + 1] {
			kept_destroy(kept)
		}
		splice(&v.kept, at, gone + 1, added + 1)
		shaped = true
	case:
		forget(v, 0, len(v.kept))
	}
	splice(&v.rows, first, gone + 1, added + 1)
	in_row := max(int(v.room / v.cell), 1)
	for line in first ..= first + added {
		if shaped {
			kept := shape_rows(v, line)
			v.kept[line - v.kept_first] = kept
			v.rows[line] = u32(max(len(kept.rows), 1))
		} else {
			v.rows[line] = guess(v, line, in_row)
		}
	}
	// The sums: of the group of the change with the same count of
	// lines, of each group from there on with another count.
	groups := (len(v.starts) + GROUP - 1) / GROUP
	until := added == gone ? (first + added) / GROUP + 1 : groups
	resize_dynamic_array(&v.groups, groups)
	for group in first / GROUP ..< until {
		sum: u32
		for rows in v.rows[group * GROUP:min((group + 1) * GROUP, len(v.rows))] {
			sum += rows
		}
		v.groups[group] = sum
	}
	v.total = 0
	for sum in v.groups {
		v.total += int(sum)
	}
	// (The lines of the change were shaped now, or are not kept.)
	restyle(v, looks[0], looks[1], first, first + added)
}

// Makes `added` places where `gone` ones were, from `at`: the ones after
// them move one time, for a change of any count of lines.
@(private)
splice :: proc(array: ^[dynamic]$T, at, gone, added: int) {
	old := len(array)
	if added > gone {
		resize_dynamic_array(array, old + added - gone)
	}
	if added != gone {
		copy(array[at + added:], array[at + gone:old])
	}
	if added < gone {
		resize_dynamic_array(array, old + added - gone)
	}
}
