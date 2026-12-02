// Port of src/text/label.ts.
package diagram_shared

import "core:math"
import "core:strings"

Span :: struct {
	text:  string,
	style: Style,
	icon:  Maybe(string),
	math:  Maybe(Math_Markup),
	width: f64,
}

Label :: struct {
	lines:       [][]Span,
	widths:      []f64,
	width:       f64,
	height:      f64,
	size:        f64,
	line_height: f64,
	// Present only when math needs extra line height. The port has no `undefined`: absent is
	// empty (a label with heights has a line at least).
	heights:     []f64,
}

LINE_HEIGHT :: 1.5
// Lines of one wrapped label sit closer, so the label reads as one block.
WRAPPED_LINE_HEIGHT :: 1.3

// const RE_BREAK = /<br\s*\/?>|\\n|\n/gi;
// const RE_TAG = /<\/?([a-zA-Z][\w-]*)(?:\s[^<>]*)?\/?>/y;
// const RE_ICON = /(fa[bklrs]?):fa-([\w-]+)/g;
// const RE_MARKUP = /[<\\\n*_]|fa[bklrs]?:fa-/;
// Each has a matcher below.

// TAG_STYLES: the style of a tag, or none.
@(private = "file")
tag_style :: proc(tag: string) -> Style {
	switch tag {
	case "b", "strong":
		return {.Bold}
	case "i", "em", "cite", "dfn", "var":
		return {.Italic}
	case "code", "kbd", "samp", "tt":
		return {.Mono}
	case "sub":
		return {.Sub}
	case "sup":
		return {.Sup}
	case "u", "ins":
		return {.Underline}
	}
	return {}
}

@(private = "file")
SHIFT :: Style{.Sub, .Sup}

// HTML_TAGS
@(private = "file")
is_html_tag :: proc(tag: string) -> bool {
	switch tag {
	case "a", "abbr", "address", "article", "aside", "audio", "b", "bdi", "bdo", "big", "blockquote", "body", "br",
	     "button", "caption", "center", "cite", "code", "col", "colgroup", "data", "dd", "del", "details", "dfn",
	     "dialog", "div", "dl", "dt", "em", "embed", "fieldset", "figcaption", "figure", "font", "footer", "form",
	     "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hr", "html", "i", "iframe", "img", "input", "ins",
	     "kbd", "label", "legend", "li", "link", "main", "map", "mark", "meta", "meter", "nav", "noscript", "object",
	     "ol", "optgroup", "option", "output", "p", "picture", "pre", "progress", "q", "rp", "rt", "ruby", "s",
	     "samp", "script", "section", "select", "small", "source", "span", "strike", "strong", "style", "sub",
	     "summary", "sup", "table", "tbody", "td", "template", "textarea", "tfoot", "th", "thead", "time", "title",
	     "tr", "track", "tt", "u", "ul", "var", "video", "wbr":
		return true
	}
	return false
}

// Break between any two Chinese or Japanese characters. Hangul is left out: Korean puts spaces between words.
// const CJK = '\\u2e80-\\u9fff\\uf900-\\ufaff\\uff00-\\uff60';
@(private = "file")
is_cjk :: proc "contextless" (c: rune) -> bool {
	return (c >= 0x2e80 && c <= 0x9fff) || (c >= 0xf900 && c <= 0xfaff) || (c >= 0xff00 && c <= 0xff60)
}

@(private = "file")
CLOSE_CHARS :: "、。，．：；！？）］｝」』】〕〉》〙〗ー…‥・ゝゞぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮ,.:;!?)]}"
@(private = "file")
OPEN_CHARS :: "（［｛「『【〔〈《〘〖([{"

@(private = "file")
is_close :: proc(c: rune) -> bool {
	return c >= 0 && strings.contains_rune(CLOSE_CHARS, c)
}

@(private = "file")
is_open_char :: proc(c: rune) -> bool {
	return c >= 0 && strings.contains_rune(OPEN_CHARS, c)
}

// Break hints: a zero-width space, and a soft hyphen, which shows as '-' where a line breaks.
// const HINT = '\\u200b\\u00ad';
@(private = "file")
is_hint :: proc "contextless" (c: rune) -> bool {
	return c == 0x200b || c == 0xad
}

@(private = "file")
SOFT_HYPHEN :: "\u00ad"

// const RE_PIECE = new RegExp(
//   `\\s*(?:[${OPEN}]*[${CJK}][${CLOSE}]*|[^\\s${CJK}${HINT}]+[${HINT}]*[${CLOSE}]*|[${HINT}]+)\\s*|\\s+`,
//   'g'
// );
// Every position starts a match, so the matches cover the text. The classes are in the BMP,
// so a character above it (two units, neither in a class) counts as one of `[^\s...]`.
@(private = "file")
pieces :: proc(text: string) -> []string {
	out := make([dynamic]string)
	advance :: proc(text: string, i: int, test: proc(c: rune) -> bool) -> int {
		i := i
		for i < len(text) {
			r := rune_at(text, i)
			if !test(r) {
				break
			}
			i += width_at(text, i)
		}
		return i
	}
	space :: proc(c: rune) -> bool {return is_space(c)}
	hint :: proc(c: rune) -> bool {return is_hint(c)}
	close :: proc(c: rune) -> bool {return is_close(c)}
	other :: proc(c: rune) -> bool {return !is_space(c) && !is_cjk(c) && !is_hint(c)}
	p := 0
	for p < len(text) {
		q := advance(text, p, space)
		if q >= len(text) {
			// \s+
			append(&out, text[p:q])
			break
		}
		token := -1
		// [OPEN]*[CJK][CLOSE]*: the opening characters back off one by one until a CJK one
		// follows them (some of them are CJK themselves).
		at := advance(text, q, is_open_char)
		for {
			r := rune_at(text, at)
			if r != -1 && is_cjk(r) {
				token = advance(text, at + width_at(text, at), close)
				break
			}
			if at == q {
				break
			}
			at -= width_before(text, at)
		}
		if token == -1 {
			r := rune_at(text, q)
			if is_hint(r) {
				// [HINT]+
				token = advance(text, q, hint)
			} else {
				// [^\sCJKHINT]+[HINT]*[CLOSE]*
				token = advance(text, q, other)
				token = advance(text, token, hint)
				token = advance(text, token, close)
			}
		}
		end := advance(text, token, space)
		append(&out, text[p:end])
		p = end
	}
	return out[:]
}

// Unique placeholders protect TeX from markup parsing and keep expressions aligned when tags are removed.
@(private = "file")
MARK :: 0xe000
@(private = "file")
MAX_MARKS :: 0x1900
// const RE_MATH = /\$\$(.+?)\$\$/g;
// const RE_MARK = /[\ue000-\uf8ff]/;
// const RE_MARKS = /([\ue000-\uf8ff])/;
@(private = "file")
is_mark :: proc "contextless" (c: rune) -> bool {
	return c >= 0xe000 && c <= 0xf8ff
}

@(private = "file")
has_mark :: proc(text: string) -> bool {
	for r in text {
		if is_mark(r) {
			return true
		}
	}
	return false
}

@(private = "file")
Marks :: struct {
	tex:  [dynamic]string,
	math: [dynamic]Maybe(Math_Markup),
}

// Set while a label with math is laid out. A package variable, as in the upstream, but one
// for each thread, so that renders on two threads do not share it.
@(private = "file", thread_local)
marks: ^Marks

// The buffer of the last text that `join_text` copied: `used` bytes of it are text, and
// the rest is free. Set while a label is laid out (`layout_label`), one for each thread.
@(private = "file")
Spare :: struct {
	data: [^]byte,
	used: int,
	size: int,
}

@(private = "file", thread_local)
spare: Spare

// Text that goes on after `a` in memory is joined without a copy: the pieces of one text
// are joined back often, and the upstream's strings make that cheap. Pieces that are not next
// to each other (text between icons that the host does not have) are copied into a buffer
// with room to grow, and the next piece goes into its free room: a copy of the whole text for
// each piece would take memory that grows with the square of the number of pieces.
@(private = "file")
join_text :: proc(a, b: string) -> string {
	if len(a) == 0 {
		return b
	}
	if len(b) == 0 {
		return a
	}
	if raw_data(a)[len(a):] == raw_data(b) {
		return string(raw_data(a)[:len(a) + len(b)])
	}
	// No other text holds the bytes after `used`, so `b` can go there.
	if raw_data(a) == spare.data && len(a) == spare.used && spare.used + len(b) <= spare.size {
		copy(spare.data[spare.used:spare.size], b)
		spare.used += len(b)
		return string(spare.data[:spare.used])
	}
	joined := make([]byte, 2 * (len(a) + len(b)))
	copy(joined, a)
	copy(joined[len(a):], b)
	spare = {raw_data(joined), len(a) + len(b), len(joined)}
	return string(joined[:spare.used])
}

@(private = "file")
dedent :: proc(text: string) -> string {
	lines := strings.split(text, "\n")
	min_indent := max(int)
	for line in lines {
		if js_trim(line) == "" {
			continue
		}
		indent := utf16_len(line[:len(line) - len(js_trim_start(line))])
		if indent < min_indent {
			min_indent = indent
		}
	}
	if min_indent == max(int) || min_indent == 0 {
		return text
	}
	for &line in lines {
		lead := utf16_len(line[:len(line) - len(js_trim_start(line))])
		line = line[utf16_offset(line, min(min_indent, lead)):]
	}
	return strings.join(lines, "\n")
}

@(private = "file")
plain :: proc(span: ^Span) -> bool {
	return span != nil && span.icon == nil && span.math == nil
}

@(private = "file")
last_span :: proc(line: ^[dynamic]Span) -> ^Span {
	return len(line) > 0 ? &line[len(line) - 1] : nil
}

@(private = "file")
push_text :: proc(line: ^[dynamic]Span, text: string, style: Style) {
	if text == "" {
		return
	}
	if marks != nil && has_mark(text) {
		found := marks
		// text.split(RE_MARKS): the text between marks, and each mark.
		start := 0
		it := Runes{s = text}
		for r, i in next_rune(&it) {
			if !is_mark(r) {
				continue
			}
			if i > start {
				push_plain(line, text[start:i], style)
			}
			start = it.at
			at := int(r) - MARK
			m: Maybe(Math_Markup)
			if at < len(found.math) {
				m = found.math[at]
			}
			if markup, ok := m.?; ok {
				append(line, Span{text = "", style = style, math = markup, width = markup.width})
			} else {
				tex := at < len(found.tex) ? found.tex[at] : "undefined"
				push_plain(line, strings.concatenate({"$$", tex, "$$"}), style)
			}
		}
		if start < len(text) {
			push_plain(line, text[start:], style)
		}
		return
	}
	push_plain(line, text, style)
}

@(private = "file")
push_plain :: proc(line: ^[dynamic]Span, text: string, style: Style) {
	decoded := decode_entities(text)
	last := last_span(line)
	if plain(last) && last.style == style {
		last.text = join_text(last.text, decoded)
	} else {
		append(line, Span{text = decoded, style = style})
	}
}

// RE_ICON at byte `at`: where the match ends, or -1.
@(private = "file")
match_icon :: proc(text: string, at: int) -> int {
	if !strings.has_prefix(text[at:], "fa") {
		return -1
	}
	name :: proc(text: string, from: int) -> int {
		i := from
		for i < len(text) && (is_word(rune(text[i])) || text[i] == '-') {
			i += 1
		}
		return i > from ? i : -1
	}
	q := at + 2
	if q < len(text) && strings.index_byte("bklrs", text[q]) != -1 && strings.has_prefix(text[q + 1:], ":fa-") {
		if end := name(text, q + 5); end != -1 {
			return end
		}
	}
	if strings.has_prefix(text[q:], ":fa-") {
		return name(text, q + 4)
	}
	return -1
}

@(private = "file")
push_icons :: proc(line: ^[dynamic]Span, text: string, style: Style) {
	if !strings.contains(text, ":fa-") {
		push_text(line, text, style)
		return
	}
	last := 0
	i := 0
	for i < len(text) {
		end := match_icon(text, i)
		if end == -1 {
			i += 1
			continue
		}
		icon := text[i:end]
		push_text(line, text[last:i], style)
		last = end
		i = end
		if icon_markup(icon) != "" {
			append(line, Span{text = "", style = style, icon = icon})
		} else if last < len(text) && text[last] == ' ' {
			// An icon the host does not have leaves no gap, nor the space that set it off from the text.
			last += 1
		} else if last == len(text) {
			before := last_span(line)
			if plain(before) {
				before.text = js_trim_end(before.text)
			}
		}
	}
	push_text(line, text[last:], style)
}

@(private = "file")
Open :: struct {
	style:  Style,
	// Sub/sup stack; only the innermost tag shifts text.
	shifts: [dynamic]Style,
}

// RE_TAG at `source[at] == '<'`: where the tag ends and its name, or -1.
@(private = "file")
match_tag :: proc(source: string, at: int) -> (end: int, name: string) {
	i := at + 1
	if i < len(source) && source[i] == '/' {
		i += 1
	}
	if i >= len(source) || !is_letter(rune(source[i])) {
		return -1, ""
	}
	start := i
	for i < len(source) && (is_word(rune(source[i])) || source[i] == '-') {
		i += 1
	}
	name = source[start:i]
	// (?:\s[^<>]*)?\/?>: after a blank, everything up to the first '<' or '>', which has to
	// be the '>'.
	if r := rune_at(source, i); r != -1 && is_space(r) {
		for i < len(source) && source[i] != '<' && source[i] != '>' {
			i += 1
		}
		if i < len(source) && source[i] == '>' {
			return i + 1, name
		}
		return -1, ""
	}
	if i < len(source) && source[i] == '/' {
		i += 1
	}
	if i < len(source) && source[i] == '>' {
		return i + 1, name
	}
	return -1, ""
}

@(private = "file")
flush :: proc(line: ^[dynamic]Span, text: ^strings.Builder, style: Style, open: ^Open) {
	shift := len(open.shifts) > 0 ? open.shifts[len(open.shifts) - 1] : Style{}
	push_icons(line, strings.clone(strings.to_string(text^)), style + shift)
	strings.builder_reset(text)
}

// Splits inline HTML and, for markdown labels, emphasis markers into styled spans.
@(private = "file")
inline :: proc(line: ^[dynamic]Span, source: string, markdown: bool, base: Style, open: ^Open) {
	style := open.style
	marked := Style{}
	text := strings.builder_make()
	i := 0
	n := len(source)
	for i < n {
		ch := source[i]
		if ch == '<' {
			end, name := match_tag(source, i)
			if end != -1 {
				tag := js_lower(name)
				closing := source[i + 1] == '/'
				bit := tag_style(tag)
				if bit & SHIFT != {} {
					flush(line, &text, style, open)
					if !closing {
						append(&open.shifts, bit)
					} else {
						// The last open tag of the kind is the one that closes.
						#reverse for s, k in open.shifts {
							if s == bit {
								ordered_remove(&open.shifts, k)
								break
							}
						}
					}
				} else if bit != {} {
					flush(line, &text, style, open)
					open.style = closing ? (open.style - bit) + (base & bit) : open.style + bit
					style = closing ? (style - bit) + (base & bit) : style + bit
				}
				// Other HTML tags are dropped and their text kept. Anything else shaped like a tag, such
				// as the type in List<T>, is text.
				if bit != {} || is_html_tag(tag) {
					i = end
					continue
				}
			}
		} else if markdown && (ch == '*' || ch == '_') {
			double := i + 1 < n && source[i + 1] == ch
			bit := double ? Style{.Bold} : Style{.Italic}
			length := double ? 2 : 1
			opening := marked & bit == {}
			prev := i > 0 ? rune_before(source, i) : ' '
			next := i + length < n ? rune_at(source, i + length) : ' '
			marker := double ? source[i:i + 2] : source[i:i + 1]
			can_open := opening && !is_space(next) && index_from(source, marker, i + length) != -1
			can_close := !opening && !is_space(prev)
			wordy := ch == '_' && is_word(prev) && is_word(next)
			if (can_open || can_close) && !wordy {
				flush(line, &text, style, open)
				marked = can_open ? marked + bit : marked - bit
				style = can_open ? style + bit : (style - bit) + (base & bit)
				i += length
				continue
			}
		}
		strings.write_byte(&text, ch)
		i += 1
	}
	flush(line, &text, style, open)
}

@(private = "file")
measure_spans :: proc(line: []Span, measurer: Text_Measurer, size: f64) -> f64 {
	total: f64 = 0
	for &span in line {
		if span.icon != nil {
			span.width = size * 1.25
		} else if m, ok := span.math.?; ok {
			span.width = m.width
		} else {
			span.width = measure(measurer, span.text, size, span.style)
		}
		total += span.width
	}
	return total
}

@(private = "file")
Wrap :: struct {
	measurer: Text_Measurer,
	size:     f64,
	out:      ^[dynamic][]Span,
	widths:   ^[dynamic]f64,
	current:  [dynamic]Span,
	width:    f64,
}

@(private = "file")
commit :: proc(w: ^Wrap, hyphen := false) {
	last := last_span(&w.current)
	if plain(last) {
		trimmed := js_trim_end(last.text)
		if hyphen && strings.has_suffix(last.text, SOFT_HYPHEN) {
			trimmed = strings.concatenate({trimmed[:len(trimmed) - len(SOFT_HYPHEN)], "-"})
		}
		if trimmed != last.text {
			last.text = trimmed
			width := measure(w.measurer, trimmed, w.size, last.style)
			w.width += width - last.width
			last.width = width
		}
	}
	append(w.out, w.current[:])
	append(w.widths, w.width)
	w.current = make([dynamic]Span)
	w.width = 0
}

@(private = "file")
wrap :: proc(line: []Span, measurer: Text_Measurer, size, max_width: f64, out: ^[dynamic][]Span, widths: ^[dynamic]f64) {
	w := Wrap {
		measurer = measurer,
		size     = size,
		out      = out,
		widths   = widths,
		current  = make([dynamic]Span),
	}
	for &span, index in line {
		if span.icon != nil || span.math != nil {
			width := size * 1.25
			if m, ok := span.math.?; ok {
				width = m.width
			}
			if w.width > 0 && w.width + width > max_width {
				commit(&w)
			}
			placed := span
			placed.width = width
			append(&w.current, placed)
			w.width += width
			continue
		}
		pieces := pieces(span.text)
		// A piece ending in a soft hyphen fits if its '-' does, or if the rest of the word does, which
		// hides the hyphen. The line only grows along a word, so no later hyphen in it fits either,
		// and the remaining width of each word makes this one check.
		soft := strings.contains(span.text, SOFT_HYPHEN)
		n := soft ? len(pieces) : 0
		own := make([]f64, n)
		rest := make([]f64, n + 1)
		for q := n - 1; q >= 0; q -= 1 {
			// A soft hyphen before a space is no break of its own: the space is.
			shy := strings.has_suffix(pieces[q], SOFT_HYPHEN)
			end := js_trim_end(pieces[q])
			own[q] = measure(measurer, shy ? end[:len(end) - len(SOFT_HYPHEN)] : end, size, span.style)
			// Word width beyond this span is unknown.
			if !shy {
				rest[q] = own[q]
			} else if q == n - 1 {
				rest[q] = index == len(line) - 1 ? own[q] : math.inf_f64(1)
			} else {
				rest[q] = own[q] + rest[q + 1]
			}
		}
		for p in 0 ..< len(pieces) {
			part := pieces[p]
			part_width := soft ? own[p] : measure(measurer, js_trim_end(part), size, span.style)
			fits: bool
			if !soft || !strings.has_suffix(part, SOFT_HYPHEN) {
				fits = w.width + part_width <= max_width
			} else {
				hyphened := strings.concatenate({part[:len(part) - len(SOFT_HYPHEN)], "-"})
				fits =
					w.width + measure(measurer, hyphened, size, span.style) <= max_width ||
					w.width + rest[p] <= max_width
			}
			if w.width > 0 && !fits {
				// Breaking at whitespace leaves a preceding soft hyphen hidden.
				trimmed := js_trim_start(part)
				commit(&w, trimmed == part)
				part = trimmed
			}
			last := last_span(&w.current)
			if plain(last) && last.style == span.style {
				last.text = join_text(last.text, part)
				// Remeasuring for each zero-width piece would take quadratic time.
				if part_width > 0 || js_trim_end(part) != part {
					before := last.width
					last.width = measure(measurer, last.text, size, last.style)
					w.width += last.width - before
				}
			} else {
				width := measure(measurer, part, size, span.style)
				append(&w.current, Span{text = part, style = span.style, width = width})
				w.width += width
			}
		}
	}
	if len(w.current) > 0 || len(out^) == 0 {
		commit(&w)
	}
}

// /[<\\\n*_]|fa[bklrs]?:fa-/
@(private = "file")
has_markup :: proc(raw: string) -> bool {
	for i in 0 ..< len(raw) {
		switch raw[i] {
		case '<', '\\', '\n', '*', '_':
			return true
		case ':':
			if strings.has_prefix(raw[i:], ":fa-") &&
			   ((i >= 2 && raw[i - 2:i] == "fa") ||
					   (i >= 3 && raw[i - 3:i - 1] == "fa" && strings.index_byte("bklrs", raw[i - 1]) != -1)) {
				return true
			}
		}
	}
	return false
}

// RE_MATH at byte `at`: the end of `$$tex$$`, and the TeX, or -1. `.+?` is the shortest run of
// one character or more, none of them a line break.
@(private = "file")
match_math :: proc(raw: string, at: int) -> (end: int, tex: string) {
	if !strings.has_prefix(raw[at:], "$$") {
		return -1, ""
	}
	start := at + 2
	i := start
	for i < len(raw) {
		r := rune_at(raw, i)
		if is_line_end(r) {
			return -1, ""
		}
		i += width_at(raw, i)
		if strings.has_prefix(raw[i:], "$$") {
			return i + 2, raw[start:i]
		}
	}
	return -1, ""
}

layout_label :: proc(
	raw: string,
	markdown: bool,
	measurer: Text_Measurer,
	size: f64,
	max_width: f64,
	base := Style{},
) -> Label {
	if raw == "" {
		return {}
	}
	// A host callback may lay out a label of its own (a render inside this one).
	outer_spare := spare
	spare = {}
	defer spare = outer_spare
	line_height := js_round(size * LINE_HEIGHT)

	if math_active() && strings.contains(raw, "$$") && !has_mark(raw) {
		found := new(Marks)
		found.tex = make([dynamic]string)
		found.math = make([dynamic]Maybe(Math_Markup))
		b := strings.builder_make(0, len(raw))
		last := 0
		i := 0
		for i < len(raw) {
			end, tex := match_math(raw, i)
			if end == -1 {
				i += 1
				continue
			}
			if len(found.tex) != MAX_MARKS {
				append(&found.tex, tex)
				strings.write_string(&b, raw[last:i])
				strings.write_rune(&b, rune(MARK + len(found.tex) - 1))
				last = end
			}
			i = end
		}
		strings.write_string(&b, raw[last:])
		if len(found.tex) > 0 {
			for tex in found.tex {
				append(&found.math, typeset(decode_entities(tex), size))
			}
			return layout_markup(strings.to_string(b), markdown, measurer, size, max_width, base, line_height, found)
		}
	}

	if !has_markup(raw) && !strings.contains(raw, "&") && !strings.contains(raw, "ﬂ") {
		text := js_trim(raw)
		width := measure(measurer, text, size, base)
		breakable := false
		for r in text {
			if r == ' ' || is_cjk(r) || is_hint(r) {
				breakable = true
				break
			}
		}
		if width <= max_width || !breakable {
			lines := make([][]Span, 1)
			lines[0] = make([]Span, 1)
			lines[0][0] = {text = text, style = base, width = width}
			widths := make([]f64, 1)
			widths[0] = width
			return {lines = lines, widths = widths, width = width, height = line_height, size = size, line_height = line_height}
		}
		lines := make([dynamic][]Span)
		widths := make([dynamic]f64)
		single := []Span{{text = text, style = base, width = width}}
		wrap(single, measurer, size, max_width, &lines, &widths)
		widest: f64 = 0
		for w in widths {
			if w > widest {
				widest = w
			}
		}
		snug := len(lines) > 1 ? js_round(size * WRAPPED_LINE_HEIGHT) : line_height
		return {
			lines = lines[:],
			widths = widths[:],
			width = widest,
			height = f64(len(lines)) * snug,
			size = size,
			line_height = snug,
		}
	}
	return layout_markup(raw, markdown, measurer, size, max_width, base, line_height, nil)
}

@(private = "file")
layout_markup :: proc(
	raw: string,
	markdown: bool,
	measurer: Text_Measurer,
	size: f64,
	max_width: f64,
	base: Style,
	line_height: f64,
	found: ^Marks,
) -> Label {
	outer := marks
	marks = found
	defer marks = outer
	label := layout_lines(raw, markdown, measurer, size, max_width, base, line_height)
	return found != nil ? with_heights(label) : label
}

// RE_BREAK at byte `at`: where the break ends, or -1. With the `i` flag, `\N` is a break too.
@(private = "file")
match_break :: proc(source: string, at: int) -> int {
	switch source[at] {
	case '\n':
		return at + 1
	case '\\':
		return at + 1 < len(source) && (source[at + 1] == 'n' || source[at + 1] == 'N') ? at + 2 : -1
	case '<':
		if at + 3 > len(source) || !ascii_equal_fold(source[at + 1:at + 3], "br") {
			return -1
		}
		i := at + 3
		for i < len(source) {
			r := rune_at(source, i)
			if !is_space(r) {
				break
			}
			i += width_at(source, i)
		}
		if i < len(source) && source[i] == '/' {
			i += 1
		}
		return i < len(source) && source[i] == '>' ? i + 1 : -1
	}
	return -1
}

@(private = "file")
layout_lines :: proc(
	raw: string,
	markdown: bool,
	measurer: Text_Measurer,
	size: f64,
	max_width: f64,
	base: Style,
	line_height: f64,
) -> Label {
	source := markdown ? js_trim(dedent(normalize_line_breaks(raw))) : js_trim(raw)
	lines := make([dynamic][]Span)
	widths := make([dynamic]f64)
	width: f64 = 0
	// HTML tags can span explicit breaks; Markdown emphasis stays local to each line.
	open := Open {
		style  = base,
		shifts = make([dynamic]Style),
	}
	// source.split(RE_BREAK)
	part_start := 0
	i := 0
	for {
		end := -1
		if i < len(source) {
			end = match_break(source, i)
			if end == -1 {
				i += 1
				continue
			}
		}
		part := source[part_start:min(i, len(source))]
		line := make([dynamic]Span)
		inline(&line, js_trim(part), markdown, base, &open)
		w := measure_spans(line[:], measurer, size)
		if w > max_width {
			wrap(line[:], measurer, size, max_width, &lines, &widths)
		} else {
			append(&lines, line[:])
			append(&widths, w)
		}
		if end == -1 {
			break
		}
		part_start = end
		i = end
	}
	for w in widths {
		if w > width {
			width = w
		}
	}
	snug := len(lines) > 1 ? js_round(size * WRAPPED_LINE_HEIGHT) : line_height
	return {
		lines = lines[:],
		widths = widths[:],
		width = width,
		height = f64(len(lines)) * snug,
		size = size,
		line_height = snug,
	}
}

with_heights :: proc(label: Label) -> Label {
	heights: []f64
	for line, i in label.lines {
		h := label.line_height
		for span in line {
			if m, ok := span.math.?; ok {
				h = max(h, math.ceil(m.height + label.size / 4))
			}
		}
		if h != label.line_height && heights == nil {
			heights = make([]f64, len(label.lines))
			for &x in heights {
				x = label.line_height
			}
		}
		if heights != nil {
			heights[i] = h
		}
	}
	if heights == nil {
		if len(label.heights) == 0 {
			return label
		}
		out := label
		out.heights = nil
		out.height = f64(len(label.lines)) * label.line_height
		return out
	}
	height: f64 = 0
	for h in heights {
		height += h
	}
	out := label
	out.heights = heights
	out.height = height
	return out
}

has_math :: proc(line: []Span) -> bool {
	for span in line {
		if span.math != nil {
			return true
		}
	}
	return false
}

line_middle :: proc(label: Label, i: int) -> f64 {
	heights := label.heights
	if len(heights) == 0 {
		return (f64(i) + 0.5) * label.line_height
	}
	top: f64 = 0
	for k in 0 ..< i {
		top += heights[k]
	}
	return top + heights[i] / 2
}

label_line :: proc(label: Label, i: int) -> Label {
	width := label.widths[i]
	height := len(label.heights) > 0 ? label.heights[i] : label.line_height
	lines := make([][]Span, 1)
	lines[0] = label.lines[i]
	widths := make([]f64, 1)
	widths[0] = width
	line := Label {
		lines       = lines,
		widths      = widths,
		width       = width,
		height      = height,
		size        = label.size,
		line_height = label.line_height,
	}
	if height != label.line_height {
		heights := make([]f64, 1)
		heights[0] = height
		line.heights = heights
	}
	return line
}
