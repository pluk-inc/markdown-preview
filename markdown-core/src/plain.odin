// The view of the source of the document (`source`): what `mdcore.odin`
// does for the page, for a view that shows the Markdown as plain text.
// The document, its source, its history, and the renderer are the same
// ones; only what is laid out and drawn is another thing. The page has
// no layout while the source shows (`Ctx.layout_valid` is false), so
// each call that asks the page for something finds nothing there.
package mdcore

import "base"
import "core:math"
import "core:sync"
import "document"
import "layout"
import "renderer"
import "source"
import "text"

// The size of the text of the source, in sizes of the text of the page,
// and how much of the soft color the number of a line has: the sizes of
// the source mode of the web editor.
PLAIN_SIZE :: 0.923
PLAIN_NUMBER_ALPHA :: 0.6
PLAIN_BAND_ALPHA :: 0.07 // of the color of the text: the band behind the line of the caret

// See the header.
@(export)
mdcore_set_source_mode :: proc "c" (handle: rawptr, on: bool) {
	context = base.core_context()
	ctx := cast(^Ctx)handle
	context.temp_allocator = ctx.temp
	// The place of the reader is a look at the source, and no frame has
	// the view of before.
	sync.lock(&ctx.source_lock)
	defer sync.unlock(&ctx.source_lock)
	sync.lock(&ctx.draw_lock)
	defer sync.unlock(&ctx.draw_lock)
	hold(ctx)
	if on == ctx.plain_on {
		return
	}
	take_place(ctx)
	if on {
		// The place of the reader in the page stays (`Ctx.place`), and
		// follows the changes of the text: the view of the source starts
		// from it (`plain_begin`).
		// The caret and the selection go to the source, as offsets of
		// it; the ones of the page are places in the texts of blocks.
		plain_take_caret(ctx)
		ctx.caret = -1
		ctx.selection = {}
		ctx.select_from = nil
		front_rows_end(ctx)
		reveal_update(ctx)
		ctx.fold_slide = nil
		// The pictures of the page show no more (an animated one would
		// go on with its frames), and the bounce of a match of Find is
		// of the page: a frame of the source ends neither.
		clear(&ctx.page.shown)
		ctx.find_bounce, ctx.bounce_shown = false, false
		renderer.set_overlay(&ctx.gpu, nil)
		layout.begin(&ctx.page, nil, ctx.style, 0)
		ctx.layout_valid = false
		ctx.plain_on = true
		if ctx.width > 0 {
			plain_begin(ctx)
		}
		// A search that is on goes on in the source.
		if len(ctx.find_needle) > 0 {
			plain_find_all(ctx, -1, false, true)
		}
	} else {
		// The text of the first row of the view goes to the top of
		// the view.
		// A view of the source that never had a width has the place of
		// the page still.
		if ctx.plain_valid {
			ctx.place = {}
			if place, known := ctx.plain_place.?; known && ctx.doc.count > 0 && place.y > ctx.plain.origin + 0.5 {
				ctx.place = {known = true, place = {at = document.address_of(&ctx.doc, clamp(place.offset, 0, len(ctx.doc.source)))}, y = place.y}
			}
		}
		plain_end(ctx)
		ctx.plain_on = false
		// A search that is on goes on in the page, which finds its
		// matches when it shows.
		clear(&ctx.plain_find)
		shrink(&ctx.plain_find)
		ctx.plain_find_active = -1
		ctx.find_active, ctx.find_source, ctx.find_stale = -1, -1, len(ctx.find_needle) > 0
		if ctx.width > 0 {
			page_begin(ctx, ctx.height)
		}
		// The caret and the selection come back to the page, at the
		// places that the page has for their offsets.
		caret, anchor := ctx.plain_caret, ctx.plain_anchor
		ctx.plain_caret, ctx.plain_unit = -1, nil
		// An offset in text that the page does not show (front matter)
		// is the first one of the page: a key there would change text
		// that is not at the caret.
		all := caret >= 0 && min(caret, anchor) <= document.bom_size(ctx.doc.source) && max(caret, anchor) == len(ctx.doc.source) && anchor != caret
		if first := ctx.doc.count > 0 ? document.block_start(&ctx.doc, 0) : ctx.doc.hidden; caret >= 0 {
			caret = caret < ctx.doc.hidden ? first : caret
			anchor = anchor < ctx.doc.hidden ? first : anchor
		}
		if all && ctx.doc.count > 0 {
			// All of the source is Select All of the page, which has
			// the panel of front matter too.
			ctx.caret = ctx.doc.hidden
			caret_changed(ctx)
			select_all_held(ctx)
		} else if caret >= 0 && ctx.doc.count > 0 && anchor != caret {
			select_held(ctx, anchor, caret)
		} else if caret >= 0 && ctx.doc.count > 0 {
			ctx.caret = clamp(caret, 0, len(ctx.doc.source))
			caret_changed(ctx)
			reveal_update(ctx)
		} else if caret >= 0 {
			ctx.caret = ctx.doc.hidden
		}
	}
	layout_changed(ctx)
}

// Starts the view of the source at the width of the view, with the place
// of the reader where it was. A view that comes from the page has the
// line of the source of the text at the top of the page, at the top.
@(private)
plain_begin :: proc(ctx: ^Ctx) {
	size := f32(ctx.style.body_size) * PLAIN_SIZE
	number := ctx.style.secondary
	number.a = u8(math.round(f32(number.a) * PLAIN_NUMBER_ALPHA))
	band := ctx.style.text
	band.a = u8(math.round(f32(band.a) * PLAIN_BAND_ALPHA))
	style := source.Style {
		face   = ctx.style.code_font,
		size   = size,
		zoom   = ctx.style.zoom > 0 ? f32(ctx.style.zoom) : 1,
		text   = ctx.style.text,
		number = number,
		selection = ctx.style.selection,
		find = ctx.style.find,
		find_active = ctx.style.find_active,
		band = band,
		colors = plain_colors(ctx),
	}
	source.begin(&ctx.plain, ctx.doc.source, style, ctx.layout_width, plain_past_end(ctx))
	ctx.plain.spans_of, ctx.plain.user = plain_spans, ctx
	source.set_active(&ctx.plain, ctx.plain_caret, nil)
	ctx.plain_valid = true
	if ctx.place.known && ctx.doc.count > 0 {
		// Of the line of the page, not of its block: a reader in the
		// middle of long code stays there. A line with no place in the
		// source (a drawing) has the start of its block.
		at := ctx.place.place.at
		at.block = clamp(at.block, 0, ctx.doc.count - 1)
		start, mapped := document.source_of(&ctx.doc, at)
		if !mapped {
			start = document.block_start(&ctx.doc, at.block)
		}
		ctx.plain_place = source.Place{offset = start, y = ctx.place.y}
	}
	ctx.place = {}
	plain_restore_place(ctx)
}

// Ends the view of the source: the page shows again, or the view goes.
@(private)
plain_end :: proc(ctx: ^Ctx) {
	source.destroy(&ctx.plain)
	plain_colors_clear(ctx)
	ctx.plain_valid = false
	ctx.plain_place = nil
}

// The empty room below the last line: half of the view that the host
// does not cover, so the last line can stand in its middle.
@(private)
plain_past_end :: proc(ctx: ^Ctx) -> f32 {
	return figure_view(ctx.height, ctx.top_inset) / 2
}

// `mdcore_resize` for the view of the source.
@(private)
plain_resize :: proc(ctx: ^Ctx, page_width, height: f32) {
	if !ctx.plain_valid {
		ctx.layout_width, ctx.height = page_width, height
		plain_begin(ctx)
		layout_changed(ctx)
		return
	}
	if page_width == ctx.layout_width && height == ctx.height {
		return
	}
	take_place(ctx)
	ctx.layout_width, ctx.height = page_width, height
	source.resize(&ctx.plain, page_width, plain_past_end(ctx))
	plain_restore_place(ctx)
	layout_changed(ctx)
}

// `take_place` for the view of the source. The caller knows that the
// host scrolled since the place was taken.
@(private)
plain_take_place :: proc(ctx: ^Ctx) {
	ctx.plain_place = source.take_place(&ctx.plain, plain_top(ctx))
}

// The place of the reader at the height it had, in the view of the
// source as it is now.
@(private)
plain_restore_place :: proc(ctx: ^Ctx) {
	if place, known := ctx.plain_place.?; known {
		source.restore_place(&ctx.plain, place)
	}
}

// After a change of the source: the view has the new text. `edit` is
// the range of the source of before that changed, and `bytes` how much
// longer the source is: the place of the reader is in the text of
// before, and moves with the text that it is in.
@(private)
plain_changed :: proc(ctx: ^Ctx, edit: document.Edit, bytes: int, change: document.Change) {
	if ctx.plain_caret >= 0 {
		// Not in a character: an edit that the core found between two
		// texts can end in one (as for the caret of the page).
		src := ctx.doc.source
		for &offset in ([]^int{&ctx.plain_caret, &ctx.plain_anchor}) {
			offset^ = offset_through(offset^, edit.start, edit.end, bytes)
			for offset^ > 0 && offset^ < len(src) && src[offset^] & 0xc0 == 0x80 {
				offset^ -= 1
			}
			// Nor before a byte order mark (a reload can bring one).
			offset^ = max(offset^, document.bom_size(src))
		}
	}
	ctx.plain_unit = nil
	ctx.plain_closers, ctx.plain_pairs_valid = 0, false
	// Also with no lines yet (a view of no width): the looks that are
	// kept are of the source of before.
	looks := plain_colors_changed(ctx, edit, bytes, change)
	if !ctx.plain_valid {
		plain_find_changed(ctx, edit, bytes)
		return
	}
	if place, known := &ctx.plain_place.?; known {
		if place.offset > edit.start && place.offset < edit.end {
			// In the text that went: the start of what took its place.
			place.offset, place.below = edit.start, 0
		} else {
			place.offset = offset_through(place.offset, edit.start, edit.end, bytes)
		}
	}
	source.edit(&ctx.plain, ctx.doc.source, edit.start, edit.end, edit.end - edit.start + bytes, looks)
	plain_restore_place(ctx)
	plain_find_changed(ctx, edit, bytes)
	plain_active(ctx)
	layout_changed(ctx)
}

// `mdcore_heading_top` for the view of the source: the height of the
// line that the heading starts at. The lines of one view above it and
// below it get their shaped text here, with the heading where it is: a
// frame that goes there then finds no line above the heading that gets
// more rows, which would move the heading down in the view.
@(private)
plain_heading_top :: proc(ctx: ^Ctx, index: int) -> (y: f64, ok: bool) {
	if !ctx.plain_valid {
		return
	}
	block := document.heading_block(&ctx.doc, index) or_return
	return plain_line_top(ctx, document.block_start(&ctx.doc, block)), true
}

@(private)
plain_line_top :: proc(ctx: ^Ctx, offset: int) -> (y: f64) {
	line := source.line_of(&ctx.plain, offset)
	y = source.line_top(&ctx.plain, line)
	if source.lay_out(&ctx.plain, y - f64(ctx.height), y + f64(ctx.height), y) {
		layout_changed(ctx)
		ctx.display_valid = false
	}
	return source.line_top(&ctx.plain, line)
}

// The top and the height of the page of the source.
@(private)
plain_area :: proc "contextless" (ctx: ^Ctx) -> (top, height: f64) {
	return ctx.plain.origin, source.content_height(&ctx.plain)
}

@(private)
plain_layout_end :: proc(ctx: ^Ctx) {
	if !ctx.plain_valid {
		return
	}
	top, height := plain_area(ctx)
	end := top + height
	if source.lay_out(&ctx.plain, end - LAID_AT_END * f64(ctx.height), end, ctx.scroll) {
		layout_changed(ctx)
	}
}
