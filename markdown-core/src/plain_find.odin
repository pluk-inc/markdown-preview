package mdcore

// Find in the view of the source (plain.odin). The search is in the
// source as it is: the marks of Markdown are found, as each other text of
// a line. The text that the reader looks for is the one of the page
// (`Ctx.find_needle`); the matches are ranges of bytes of the source,
// and a change of the text reads only the text around it again
// (`document.text_find_update`). The page has its own matches, which it
// finds again when it shows.

import "core:c"
import "core:time"
import "document"
import "source"

// The first match that starts at an offset or after it; the count of
// the matches for none.
@(private)
plain_find_from :: proc(ctx: ^Ctx, offset: int) -> int {
	lo, hi := 0, len(ctx.plain_find)
	for lo < hi {
		mid := (lo + hi) / 2
		if int(ctx.plain_find[mid][0]) < offset {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// Where the match that the reader is at starts; -1 for none.
@(private)
plain_find_at :: proc(ctx: ^Ctx) -> int {
	return ctx.plain_find_active >= 0 ? int(ctx.plain_find[ctx.plain_find_active][0]) : -1
}

// The offset of the first row of the view: a search starts there. (Of
// the row and not of its line: a reader far down a long paragraph is
// not taken up to its first match.)
@(private)
plain_find_top :: proc(ctx: ^Ctx) -> int {
	if !ctx.plain_valid {
		return 0
	}
	return source.take_place(&ctx.plain, plain_top(ctx)).offset
}

// The match that a search starts at: the first one at or after the first
// line of the view, or backwards the one before it.
@(private)
plain_find_first :: proc(ctx: ^Ctx, backwards: bool) -> int {
	count := len(ctx.plain_find)
	next := plain_find_from(ctx, plain_find_top(ctx))
	return (backwards ? next + count - 1 : next) % count
}

// Finds the text of the search in all of the source: for a new text,
// and for a view that shows while a search is on. The reader is at the
// match of `stay` when one starts there, else at the first one from the
// top of the view (`backwards`: the one before it), which they did not
// step to when `unseen` says so. The caller holds the two locks.
@(private)
plain_find_all :: proc(ctx: ^Ctx, stay: int, backwards, unseen: bool) {
	clear(&ctx.plain_find)
	ctx.plain_find_active, ctx.find_unseen = -1, false
	document.text_find(ctx.doc.source, ctx.find_needle, ctx.find_word_start, &ctx.plain_find)
	count := len(ctx.plain_find)
	if count == 0 {
		shrink(&ctx.plain_find)
		return
	}
	if at := plain_find_from(ctx, max(stay, 0)); stay >= 0 && at < count && int(ctx.plain_find[at][0]) == stay {
		ctx.plain_find_active = at
		return
	}
	ctx.plain_find_active = plain_find_first(ctx, backwards)
	ctx.find_unseen = unseen
}

// The matches after a change of the source (`plain_changed`). The reader
// stays at the match that they were at, or is at the one after it when
// the change took it out.
@(private)
plain_find_changed :: proc(ctx: ^Ctx, edit: document.Edit, bytes: int) {
	if len(ctx.find_needle) == 0 {
		return
	}
	at := plain_find_at(ctx)
	had := at >= 0
	gone := had && at < edit.end && at + len(ctx.find_needle) > edit.start
	document.text_find_update(ctx.doc.source, ctx.find_needle, ctx.find_word_start, &ctx.plain_find, edit.start, edit.end, edit.end - edit.start + bytes)
	ctx.plain_find_active = -1
	count := len(ctx.plain_find)
	if count == 0 {
		ctx.find_unseen = false
		return
	}
	if !had {
		// The text has the needle now, and had none of it.
		at = plain_find_top(ctx)
		gone = true
	} else if !gone {
		at = offset_through(at, edit.start, edit.end, bytes)
	} else {
		at = edit.start
	}
	next := plain_find_from(ctx, at)
	gone ||= next >= count || int(ctx.plain_find[next][0]) != at
	ctx.plain_find_active = next % count
	ctx.find_unseen ||= gone
}

// `mdcore_find` for the source. The caller holds the lock of the state.
@(private)
plain_find :: proc(ctx: ^Ctx, asked, needle: []u8, word_start, backwards, bounce: bool, index, total: ^c.long, top, height: ^f64) -> bool {
	if string(asked) == string(ctx.find_query) && word_start == ctx.find_word_start {
		// The same text again: a step from the match that the reader
		// is at.
		count := len(ctx.plain_find)
		if count == 0 {
			return false
		}
		// (A list with a match has one that the reader is at.)
		ctx.plain_find_active = find_step(ctx.plain_find_active, count, ctx.find_unseen, backwards)
		ctx.find_unseen = false
	} else {
		// A new text: the reader stays at the match that they are at
		// when the new text is there too.
		stay := plain_find_at(ctx)
		find_set(ctx, asked, needle, word_start)
		plain_find_all(ctx, stay, backwards, false)
	}
	count := len(ctx.plain_find)
	index^, total^ = c.long(ctx.plain_find_active + 1), c.long(count)
	if !ctx.plain_valid {
		return false
	}
	at := plain_find_at(ctx)
	// The row of the match is of the shaped text of its line.
	if at >= 0 && source.measure(&ctx.plain, at, plain_top(ctx)) {
		layout_changed(ctx)
	}
	// The matches are in the list of the selection: the text is as it
	// was.
	if ctx.display_valid {
		show_selection(ctx)
	}
	if at < 0 {
		return false
	}
	_, y := source.caret_spot(&ctx.plain, at, false)
	top^, height^ = y, f64(ctx.plain.row)
	ctx.find_bounce = bounce
	if bounce {
		ctx.find_bounced = time.tick_now()
	}
	return true
}
