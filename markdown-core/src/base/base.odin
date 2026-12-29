// Types that every package of the core shares. Nothing here depends on a
// platform.
package base

Color :: [4]u8 // r, g, b, a; not premultiplied

// A font object of the platform's text system (a CTFont on Apple systems).
// The text package is the only one that looks inside.
Font :: distinct rawptr

// The reader's alignment of text (`Style.text_align`), the numbers of
// `mdcore_style.text_align`.
Text_Align :: enum i32 {
	Document, // the document's own
	Left,
	Center,
	Right,
	Justified,
}

Align :: enum u8 {
	Left,
	Center,
	Right,
	// Each line of the text as wide as its room, but the last one and a
	// line that ends with a line break, which stand at the start edge.
	Justified,
	Force_Left,
}

Quad_Kind :: enum u32 {
	Rect       = 0, // solid color; uv.x = corner radius in px
	Gray_Glyph = 1, // coverage from the gray atlas, tinted with the color
	Color_Glyph = 2, // premultiplied BGRA from the color atlas
	Picture    = 3, // all of the texture of a picture; uv.x = corner radius in px
}

// What the renderer draws: one instance for each rectangle or glyph.
// Positions are device pixels, relative to the origin of the display list.
// The layout of this struct is the same as `Instance` in the shaders.
Quad :: struct #packed {
	pos:    [2]f32,
	size:   [2]f32,
	uv:     [2]f32, // glyphs: atlas origin in px
	// glyphs: size in the atlas in px. rects: a second corner radius in
	// px, and the corners that have it (1 top left, 2 top right, 4 bottom
	// left, 8 bottom right; shaders/quad.metal).
	uvsize: [2]f32,
	color:  Color,
	kind:   Quad_Kind,
}

// One step of the outline of a shape that no font has (a tall root, a
// long brace of a formula). The points that the step has not are 0.
Step :: struct {
	op:             Step_Op,
	x1, y1, x2, y2: f32, // the control points of a curve
	x, y:           f32, // where the step ends
}

Step_Op :: enum u32 {
	Move,
	Line,
	Cubic,
	Quad,
	Close,
}

// A picture of a display list: the number of its pixels at the renderer,
// where it is (a quad of the kind `.Picture`), how many pixels the place
// shows, and the part of the pixels that the quad shows (x, y, width,
// height, in parts of them; `ALL_PIXELS` for all). A part can reach out
// of the pixels: nothing shows there. The picture of a zoomed figure
// shows pixels of a view before that way (`layout.zoom_pixels`).
Shown_Picture :: struct {
	id:     u32,
	quad:   Quad,
	pixels: [2]i32,
	view:   [4]f32,
}

ALL_PIXELS :: [4]f32{0, 0, 1, 1}

// The reader style that the host gives the core. It mirrors `mdcore_style`
// in include/mdcore.h field by field.
Style :: struct {
	body_font:       Font,
	bold_font:       Font,
	heading_font:    Font,
	code_font:       Font,
	body_size:       f64, // points
	line_height:     f64, // multiple of the body size
	column_width:    f64, // points; 0 = the full width of the view
	page_padding:    f64, // points, left and right of the column (not on paper), and the unit of the room above and below the blocks
	column_inset:    f64, // points, left and right inside the column
	text:            Color,
	secondary:       Color,
	link:            Color,
	code_background: Color,
	code_border:     Color,
	code_block:      Color, // the fill of the card of a code block
	rule:            Color,
	quote_bar:       Color,
	selection:       Color,
	find:            Color, // the highlight of a match of Find
	find_active:     Color, // and of the match that the reader is at
	// The line around selected cells of a table (`document.Cells`),
	// and a light tint of it fills them.
	selection_edge:  Color,
	// Behind an item of a sequence of front matter (`layout.Panel`).
	token:           Color,
	token_hover:     Color, // and behind the item below the pointer
	// The colors of the series of a chart in a diagram and of what a
	// diagram marks as critical. Alpha 0: the diagram library's color.
	chart:           [8]Color,
	critical:        Color,
	// The colors of the roles of code, in the order of `extension.Role`
	// after `Plain`: keyword, string, comment, doc keyword, number, type,
	// builtin, declaration, function, variable, preprocessor, attribute,
	// url. A color with alpha 0 means the color of the text.
	code:            [13]Color,
	// The zoom of the page: 1 (or 0) for none. The sizes above have it
	// already; a figure (a diagram) is made at the sizes of a page with
	// no zoom and is drawn this much larger, as a web page does it.
	zoom:            f64,
	// The reader's alignment of the lines of paragraphs, headings, and
	// list items (the Text alignment setting). Text that HTML aligns
	// keeps its alignment, and code and tables keep theirs.
	text_align:      Text_Align,
	// Settings → Reading → Strict line breaks: a line break of the
	// source in a paragraph is a space, and its lines flow into one.
	// Off, as the web page: each such line break is a line break.
	strict_line_breaks: bool,
	// Settings → Customize Theme → character and word spacing, in parts
	// of the size of the text (`em`), as the web page's `letter-spacing`
	// and `word-spacing`: room after each character, and more after each
	// space, of all text but code. 0 for none.
	letter_spacing:  f64,
	word_spacing:    f64,
	// The colors of the icon and the title of an alert, by kind: note,
	// tip, important, warning, caution, abstract, question (the other
	// kinds take one of these: `layout.alert_color`). Alpha 0: the core's
	// own one.
	alert:           [7]Color,
	// Paper (print and export): the height of the printable area of a
	// page, in points; 0 for a view. On paper a table never scrolls
	// sideways, code wraps, each alert shows open, and no picture or
	// figure is higher than a page (`layout`, paper.odin).
	paper:           f64,
	// Behind text in "<mark>". Alpha 0: the core's own one.
	highlight:       Color,
	// The dark look of the page (`prefers-color-scheme: dark`).
	dark:            bool,
	// The room above the first block of the page, in points; 0 for the
	// layout's own one (`layout.page_top`).
	page_top:        f64,
	// The fonts of the page of release notes: of its titles, and of its
	// text of the medium weight. Nil: the font of headings.
	title_font:      Font,
	medium_font:     Font,
}

// Sizes that follow the body size, as in the app's reader style sheet.
Metrics :: struct {
	body:         f32,
	line_height:  f32, // multiple
	column:       f32, // 0 = full width
	page_pad:     f32,
	inset:        f32, // inside the column
	paragraph:    f32, // space above a paragraph
	list_item:    f32, // space above a list item
	list_indent:  f32,
	quote_indent: f32,
	large_block:  f32, // space above a table
	code_size:    f32,
}

metrics :: proc(style: Style) -> Metrics {
	body := f32(style.body_size)
	return Metrics {
		body = body,
		line_height = f32(style.line_height),
		column = f32(style.column_width),
		page_pad = f32(style.page_padding),
		inset = max(f32(style.column_inset), 0),
		paragraph = body * 0.8,
		list_item = body * 0.2,
		// One step for each list: the text of an item one step in from the
		// edge where its "-" was typed, the bullet a little in from that
		// edge; a list in an item has its marks under the text of the item.
		list_indent = body * 1.6,
		quote_indent = body * 1.5,
		large_block = body * 1.6,
		code_size = body * 0.9,
	}
}
