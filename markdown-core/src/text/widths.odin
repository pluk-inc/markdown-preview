package text

import "../base"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

// The first and the number of the characters that `Widths` knows: the
// ASCII characters that show.
@(private)
WIDTHS_FIRST :: 0x20
@(private)
WIDTHS_COUNT :: 0x7f - WIDTHS_FIRST

// A number of `Widths` that was not asked for yet, and one of text that
// the font does not shape as its own glyph for each character.
@(private)
WIDTH_NEW :: -1e300
@(private)
WIDTH_NONE :: 1e300

// The widths of ASCII text in one font, with no shaping of the text: the
// text system shapes each character and each pair of characters one
// time, and the width of a text is the sum of what its characters and
// its pairs gave. That sum is the width that the shaped text has, as
// long as the font shapes each character to its own glyph and only
// moves it for the one beside it (kerning).
//
// What is not such a sum, in three steps:
//
// - A pair that the font shapes to other glyphs (a ligature) has no
//   number.
// - A character that is its own glyph alone and another one between
//   other characters is contextual (the ":" of the font of the system
//   between capital letters and digits, with other kerning: "V:V" was
//   1.8 points wider than its pairs). It has a number for each two
//   characters that it stands between (`widths_between`), shaped one
//   time for the two, so "12:30:07" is a sum.
// - A word with a pair that has no number, with two contextual
//   characters side by side, or that is not ASCII has no sum: it is
//   shaped one time as a whole and kept (`Word`).
//
// So the text system shapes what is new in the characters and the
// words of a text, not each text. Measured: where a text has a width
// here, it is the width of the shaped text below 0.001 points, for
// each of the 857,375 texts of three ASCII characters in three faces
// of the font of the system, for the 28,561 texts of five characters
// with a ":" in the middle, from 13 characters, in four of its faces,
// for 23,375 texts of 2 to 14 random characters in each of 25 fonts of
// the system, and for 300 texts of words of 14 scripts (Latin with
// accents, Cyrillic, Greek, Chinese, Japanese, Korean, Thai, emoji) in
// each of 17 fonts. That is a measure and no proof: a font can shape a
// character by more than the two beside it in a way that this does
// not find (before the check between two characters, one text of a
// font of hand writing was 4.8 points off). A caller that needs the
// exact width shapes some of its texts and looks (`widths_distrust`).
//
// Shaping a table cell costs about 7 microseconds, and this sum about
// 0.1: a table of many rows is measured with this, and only the cells
// that show are shaped.
Widths :: struct {
	font:            base.Font, // retained
	ascent, descent: f32, // of the font, as a line of its text has them
	// A text in the font was not as wide as its sum: no text of the
	// font is measured here.
	distrusted:      bool,
	splits_scripts:  Maybe(bool),
	// The width of each character alone.
	single:          [WIDTHS_COUNT]f64,
	// For each first character, made when a text has it: what each pair
	// with it is wider than its two characters alone (less than 0 for
	// most pairs with kerning).
	pairs:           [WIDTHS_COUNT][]f64,
	// The characters that the font gives another glyph between other
	// characters (the ":" of the font of the system between capital
	// letters and digits): such a one has a number for each two
	// characters that it stands between (`between`), not a pair with
	// each of the two.
	contextual:      bit_set[0 ..< WIDTHS_COUNT;u128],
	// For a contextual character and the characters before and after
	// it (`widths_between`): the numbers of the character there.
	between:         map[u32]Between,
	// The words that have no sum (`Word`), by their bytes. The keys are
	// memory of their own.
	words:           map[string]Word,
}

// A word that the sum of characters and pairs cannot measure (a
// character that is not ASCII, or one that the font gives another
// glyph in it: "12:30", "Привет", "🙂"), shaped one time as a whole: its
// width alone, and what a space before it and a space after it make
// the two wider than they are alone. The last two are made when a text
// has the word beside a space.
//
// So the text system shapes a text one time for each word that is new,
// not one time for each cell that has it. The sum of such words with
// their spaces is the width of the shaped text as long as a space is
// placed by the two glyphs beside it only.
Word :: struct {
	width, left, right: f64,
}

// How many words a font keeps, and how long a word can be: 4 MB of
// words at most, with the room of the list. When a font has its number
// of words, all of them go and the list starts again: the words of a
// text that is gone do not hold the room of the ones of the text that
// is there. A table of a million words that all differ costs what it
// cost with no `Widths`. A longer word has no width here (the caller
// shapes its text).
@(private)
WORDS_MOST :: 32768
@(private)
WORD_BYTES_MOST :: 128

// How many numbers of contextual characters a font keeps (`between`).
// One such character has 9,216 at most; a font with more of them than
// this has room for is one that shapes each letter by the ones around
// it, and its words are shaped as a whole.
@(private)
BETWEEN_MOST :: 32768

// The numbers of a contextual character between two characters, from
// the three shaped as one text: what the glyph before it is wider
// than alone, how wide its own glyph is there, and what the glyph
// after it is wider than alone. A width of `WIDTH_NONE`: no numbers.
@(private)
Between :: struct {
	kern, single, after: f64,
}

// One byte of a text: the width of its character alone, and what the
// pair of it and the character before it is wider than the two alone.
// A contextual character has the width of its glyph between the two
// characters beside it, and the character after it has no pair with
// it: that one is as wide as its glyph after the character (`Between`).
// `fixed`: no line ends before or after the byte in its word with no
// shaping. A byte of a word that was shaped as a whole (`Word`), whose
// width is all at its first byte; and a contextual character: a line
// of the text system that starts or ends beside one has another width
// than its bytes have in the text (measured: 0.15 points for "1g"
// after a ":", and not the width of "1g" as a text of its own in each
// case).
Advance :: struct {
	single, kern: f64,
	fixed:        bool,
}

widths_create :: proc(font: base.Font) -> ^Widths {
	w := new(Widths)
	w.font = font_retain(font)
	w.ascent, w.descent, _ = font_metrics(font)
	for &single in w.single {
		single = WIDTH_NEW
	}
	return w
}

widths_destroy :: proc(w: ^Widths) {
	if w == nil {
		return
	}
	for row in w.pairs {
		delete(row)
	}
	words_clear(w)
	delete(w.words)
	delete(w.between)
	font_release(w.font)
	free(w)
}

// A text of the font was shaped and is not as wide as `widths_measure`
// said: the font is not as `Widths` needs it, and no text of it is
// measured from now on.
widths_distrust :: proc(w: ^Widths) {
	w.distrusted = true
}

@(private)
words_clear :: proc(w: ^Widths) {
	for word in w.words {
		delete(word)
	}
	clear(&w.words)
}

// The number of the space in the tables of `Widths`.
@(private)
SPACE :: ' ' - WIDTHS_FIRST

// The width of `s` on one line in the font, as `paragraph_natural_width`
// gives it for a paragraph of that text: all of a run of one font
// (text of two spans with one font is one run). `each`, when it is
// given: the numbers of each byte of `s`.
//
// Most texts are a sum of their characters and pairs (`widths_sum`).
// One that is not is measured word by word (what is between its
// spaces): a word that has a sum by it, and each other word by its
// shaped text, which is kept (`Word`). False for text that this cannot
// measure: a word with a byte that is no character (a line break, a
// tab), and a word that has no sum and is too long or of a script
// from right to left. A text with a mark before a letter of another
// script is one word, with its spaces, in a font that splits them
// (`font_splits_scripts`).
widths_measure :: proc(w: ^Widths, s: string, each: []Advance = nil) -> (width: f64, ok: bool) {
	if w.distrusted {
		return 0, false
	}
	if sum, _, summed := widths_sum(w, s, {last = -1}, -1, each); summed {
		return sum, true
	}
	if (w.splits_scripts.? or_else true) && script_turns_after_mark(s) {
		if w.splits_scripts == nil {
			w.splits_scripts = font_splits_scripts(w.font)
		}
		if w.splits_scripts.? {
			whole := widths_word(w, s, left = false, right = false) or_return
			for &byte in each {
				byte = {fixed = true}
			}
			if each != nil {
				each[0].single = whole.width
			}
			return whole.width, true
		}
	}
	at := Sum_Place {
		last = -1,
	}
	// What the space after a word that was shaped as a whole is wider
	// for that word (`Word.right`): it has no pair with it.
	right: f64
	for i := 0; i < len(s); {
		end := i + 1
		if s[i] != ' ' {
			for end < len(s) && s[end] != ' ' {
				end += 1
			}
		}
		piece := each == nil ? nil : each[i:end]
		sum, after, summed := widths_sum(w, s[i:end], at, end < len(s) ? SPACE : -1, piece)
		if summed {
			// A space, or a word with a sum.
			width += sum + right
			if piece != nil {
				piece[0].kern += right
			}
			at, right = after, 0
		} else {
			word := widths_word(w, s[i:end], left = at.last == SPACE, right = end < len(s)) or_return
			left := at.last == SPACE ? word.left : 0
			width += word.width + left
			for &byte in piece {
				byte = {fixed = true}
			}
			if piece != nil {
				piece[0].single, piece[0].kern = word.width, left
			}
			at, right = {last = -1}, word.right
		}
		i = end
	}
	return width, true
}

@(private)
Script :: enum u8 {
	None,
	Latin,
	Greek,
	Cyrillic,
	Other,
}

@(private)
script_of :: proc(char: rune) -> Script {
	if !unicode.is_letter(char) {
		return .None
	}
	switch char {
	case 0 ..= 0x2af, 0x1e00 ..= 0x1eff, 0x2c60 ..= 0x2c7f, 0xa720 ..= 0xa7ff, 0xfb00 ..= 0xfb06:
		return .Latin
	case 0x370 ..= 0x3ff, 0x1f00 ..= 0x1fff:
		return .Greek
	case 0x400 ..= 0x52f, 0x1c80 ..= 0x1c8f, 0xa640 ..= 0xa69f:
		return .Cyrillic
	}
	return .Other
}

@(private)
script_turns_after_mark :: proc(s: string) -> bool {
	last: Script
	mark := false
	for char in s {
		script := script_of(char)
		if script == .None {
			mark = char != ' '
			continue
		}
		if mark && last != .None && script != last {
			return true
		}
		last, mark = script, false
	}
	return false
}

// What a sum goes on from: the character before the place, for its
// pair (below 0 for none), and what the character at the place is
// wider after a contextual character (`Between.after`).
@(private)
Sum_Place :: struct {
	last:  int,
	extra: f64,
}

// The sum of the characters and the pairs of some ASCII characters,
// from `at` on, with the character `next` after them (below 0 for
// none). Returns what the text after them goes on from. False for a
// text with a character or a pair that has no number.
@(private)
widths_sum :: proc(w: ^Widths, s: string, at: Sum_Place, next: int, each: []Advance) -> (width: f64, after: Sum_Place, ok: bool) {
	at := at
	#no_bounds_check for i in 0 ..< len(s) {
		c := int(s[i]) - WIDTHS_FIRST
		if c < 0 || c >= WIDTHS_COUNT {
			return
		}
		single := widths_single(w, c) + at.extra
		pair: f64
		if c in w.contextual {
			// Its numbers are of it and the two characters beside it: no
			// pair with the one before it, and the one after it has
			// none with it.
			following := next
			if i + 1 < len(s) {
				following = int(s[i + 1]) - WIDTHS_FIRST
				if following < 0 || following >= WIDTHS_COUNT {
					return
				}
			}
			between := widths_between(w, at.last, c, following)
			// Not after another one: that one is no neighbour with
			// numbers.
			single, pair = between.single + at.extra, between.kern
			at = {-1, between.after}
		} else {
			if at.last >= 0 {
				pair = widths_pair(w, at.last, c)
			}
			at = {c, 0}
		}
		// A character or a pair with no number is larger than each sum.
		if single + pair >= WIDTH_NONE / 2 {
			return
		}
		width += single + pair
		if each != nil {
			each[i] = {single = single, kern = pair, fixed = c in w.contextual}
		}
	}
	return width, at, true
}

// The width of a character alone, or `WIDTH_NONE`.
@(private)
widths_single :: #force_inline proc(w: ^Widths, char: int) -> f64 {
	#no_bounds_check {
		single := w.single[char]
		if single == WIDTH_NEW {
			single = widths_shape(w, -1, char)
		}
		return single
	}
}

// What the pair of two characters is wider than the two alone, or
// `WIDTH_NONE`.
@(private)
widths_pair :: #force_inline proc(w: ^Widths, first, second: int) -> f64 {
	#no_bounds_check {
		row := w.pairs[first]
		pair := row == nil ? WIDTH_NEW : row[second]
		if pair == WIDTH_NEW {
			pair = widths_shape(w, first, second)
		}
		return pair
	}
}

// The numbers of a contextual character between the characters `before`
// and `after` (below 0 for none: the edge of its run), shaped one time
// for the two. So "12:30:07" is a sum, with one shaping for each two
// characters that a ":" stands between, not one for each time. No
// numbers when one of the two is contextual too ("::"), has no number,
// or is another glyph beside the character; the word is then shaped as
// a whole (`Word`).
@(private)
widths_between :: proc(w: ^Widths, before, char, after: int) -> Between {
	NONE :: Between {
		single = WIDTH_NONE,
	}
	key := u32(char) << 16 | u32(before + 1) << 8 | u32(after + 1)
	if found, has := w.between[key]; has {
		return found
	}
	text: [3]u8
	count, at := 0, 0
	for n, side in ([2]int{before, after}) {
		if side == 1 {
			at = count
			text[count] = u8(char + WIDTHS_FIRST)
			count += 1
		}
		if n < 0 {
			continue
		}
		if widths_single(w, n) == WIDTH_NONE || n in w.contextual {
			return NONE
		}
		text[count] = u8(n + WIDTHS_FIRST)
		count += 1
	}
	// Where each of the glyphs starts, and where the last one ends.
	starts: [4]f64
	width, own := widths_shaped(w, string(text[:count]), skip = at, starts = &starts)
	starts[count] = width
	number := NONE
	if own {
		number = {
			kern   = before >= 0 ? starts[1] - w.single[before] : 0,
			single = starts[at + 1] - starts[at],
			after  = after >= 0 ? width - starts[at + 1] - w.single[after] : 0,
		}
	}
	if len(w.between) < BETWEEN_MOST {
		w.between[key] = number
	}
	return number
}

// True for a character that ends a line, or is none that shows.
is_line_break :: proc(char: rune) -> bool {
	return char < 0x20 || char == 0x7f || char == 0x85 || char == 0x2028 || char == 0x2029
}

// The word of some bytes that has no sum, shaped when it is new. `left`
// and `right`: a space is before it, and after it. False for a word
// that has no width here: one that is too long, one with a byte or a
// character that is a line break or no character, and one from right
// to left.
@(private)
widths_word :: proc(w: ^Widths, s: string, left, right: bool) -> (word: Word, ok: bool) {
	if len(s) > WORD_BYTES_MOST {
		return
	}
	space := widths_single(w, SPACE)
	if space == WIDTH_NONE {
		return
	}
	found := &w.words[s]
	if found == nil {
		for i := 0; i < len(s); {
			char, size := utf8.decode_rune_in_string(s[i:])
			if is_line_break(char) || (char == utf8.RUNE_ERROR && size <= 1) {
				return
			}
			// Text from right to left (Hebrew, Arabic, and the marks
			// that turn a text): the space beside such a word stands at
			// its other side, beside another glyph, so the word has no
			// `left` and `right` that are true in each text (measured:
			// 0.2 to 1.9 points off).
			if (char >= 0x590 && char <= 0x8ff) || (char >= 0xfb1d && char <= 0xfdff) || (char >= 0xfe70 && char <= 0xfeff) || (char >= 0x10800 && char <= 0x10fff) || (char >= 0x1e800 && char <= 0x1efff) || char == 0x200e || char == 0x200f || (char >= 0x202a && char <= 0x202e) || (char >= 0x2066 && char <= 0x2069) {
				return
			}
			i += size
		}
		// No room: the words of before go.
		if len(w.words) >= WORDS_MOST {
			words_clear(w)
		}
		key := strings.clone(s)
		w.words[key] = {f64(text_width(s, w.font)), WIDTH_NEW, WIDTH_NEW}
		found = &w.words[key]
	}
	// A shaping for each side. One shaping of the word between two
	// spaces, with the places of the word and of the second space
	// (`CTLineGetOffsetForStringIndex`), gives other numbers for some
	// words ("…" was 0.28 points off in the font of the system): the
	// place of a caret is not always where the next glyph starts.
	buffer: [WORD_BYTES_MOST + 1]u8
	if left && found.left == WIDTH_NEW {
		buffer[0] = ' '
		copy(buffer[1:], s)
		found.left = f64(text_width(string(buffer[:len(s) + 1]), w.font)) - space - found.width
	}
	if right && found.right == WIDTH_NEW {
		copy(buffer[:], s)
		buffer[len(s)] = ' '
		found.right = f64(text_width(string(buffer[:len(s) + 1]), w.font)) - space - found.width
	}
	return found^, true
}

// The characters that each character is shaped between, to see if it
// is its own glyph there: capital letters, digits, small letters, and
// itself ("?" is the character).
@(private)
WIDTHS_BETWEEN :: "H?H0?0n?n???"

@(private)
Ascii_Shape :: struct {
	width:   f64,
	count:   int,
	glyphs:  [len(WIDTHS_BETWEEN)]u16,
	indices: [len(WIDTHS_BETWEEN)]int,
	starts:  [len(WIDTHS_BETWEEN)]f64,
}

// Shapes a text of some ASCII characters in the font of `w`: its width,
// and true when the font shaped it to the glyph of each of its
// characters, in that font (no other font took its place, no glyph
// stands for two characters or is another form). `only`: the test is
// for that character alone; `skip`: not for the character at that
// place. `starts`, when it is given: where the glyph of each character
// starts, for a text that has one glyph for each character, in their
// order (false if not).
@(private)
widths_shaped :: proc(w: ^Widths, s: string, only: u8 = 0, skip := -1, starts: ^[4]f64 = nil) -> (width: f64, own: bool) {
	shaped, own_font := shape_ascii(s, w.font)
	width = shaped.width
	if !own_font {
		return width, false
	}
	if starts != nil {
		if shaped.count != len(s) {
			return width, false
		}
		for index, k in shaped.indices[:shaped.count] {
			if index != k {
				return width, false
			}
			starts[k] = shaped.starts[k]
		}
	}
	for i in 0 ..< len(s) {
		if (only != 0 && s[i] != only) || i == skip {
			continue
		}
		glyph := font_glyph(w.font, rune(s[i]))
		has := false
		for index, k in shaped.indices[:shaped.count] {
			has ||= index == i && shaped.glyphs[k] == glyph
		}
		if glyph == 0 || !has {
			return width, false
		}
	}
	return width, (only != 0 || skip >= 0) || shaped.count == len(s)
}

// Shapes one character (`first` below 0), or a pair, and keeps what it
// gave: its width, or `WIDTH_NONE`. A character that is its own glyph
// alone and another one between other characters is contextual.
@(private)
widths_shape :: proc(w: ^Widths, first, second: int) -> f64 {
	if first < 0 {
		char := u8(second + WIDTHS_FIRST)
		one := [1]u8{char}
		width, own := widths_shaped(w, string(one[:]))
		if own {
			pattern := WIDTHS_BETWEEN
			between: [len(WIDTHS_BETWEEN)]u8
			for &b, i in between {
				b = pattern[i] == '?' ? char : pattern[i]
			}
			if _, same := widths_shaped(w, string(between[:]), only = char); !same {
				w.contextual += {second}
			}
		}
		w.single[second] = own ? width : WIDTH_NONE
		return w.single[second]
	}
	if w.pairs[first] == nil {
		w.pairs[first] = make([]f64, WIDTHS_COUNT)
		for &pair in w.pairs[first] {
			pair = WIDTH_NEW
		}
	}
	// The two characters are there: `widths_sum` asked for them before
	// the pair.
	a, b := w.single[first], w.single[second]
	two := [2]u8{u8(first + WIDTHS_FIRST), u8(second + WIDTHS_FIRST)}
	width, own := widths_shaped(w, string(two[:]))
	w.pairs[first][second] = own && a != WIDTH_NONE && b != WIDTH_NONE ? width - a - b : WIDTH_NONE
	return w.pairs[first][second]
}

// How a character of ASCII is in a line break, for `widths_break`.
@(private)
Break_Class :: enum u8 {
	Other, // the text system can break a line at it in a way that is not known here
	Space,
	Word, // no line breaks at it
	Open, // at the start of a word: no line breaks after it
	Close, // at the end of a word: no line breaks before it
	Hyphen, // in a word: a line can break after it, before a letter
}

@(private, rodata)
BREAK_CLASSES := [WIDTHS_COUNT]Break_Class {
	' ' - WIDTHS_FIRST = .Space,
	'0' - WIDTHS_FIRST ..= '9' - WIDTHS_FIRST = .Word,
	'A' - WIDTHS_FIRST ..= 'Z' - WIDTHS_FIRST = .Word,
	'a' - WIDTHS_FIRST ..= 'z' - WIDTHS_FIRST = .Word,
	'\'' - WIDTHS_FIRST = .Word,
	'"' - WIDTHS_FIRST = .Word,
	'#' - WIDTHS_FIRST = .Word,
	'&' - WIDTHS_FIRST = .Word,
	'*' - WIDTHS_FIRST = .Word,
	'@' - WIDTHS_FIRST = .Word,
	'=' - WIDTHS_FIRST = .Word,
	'_' - WIDTHS_FIRST = .Word,
	'<' - WIDTHS_FIRST = .Word,
	'>' - WIDTHS_FIRST = .Word,
	'~' - WIDTHS_FIRST = .Word,
	'^' - WIDTHS_FIRST = .Word,
	'`' - WIDTHS_FIRST = .Word,
	'-' - WIDTHS_FIRST = .Hyphen,
	'(' - WIDTHS_FIRST = .Open,
	'[' - WIDTHS_FIRST = .Open,
	'{' - WIDTHS_FIRST = .Open,
	'.' - WIDTHS_FIRST = .Close,
	',' - WIDTHS_FIRST = .Close,
	';' - WIDTHS_FIRST = .Close,
	':' - WIDTHS_FIRST = .Close,
	'!' - WIDTHS_FIRST = .Close,
	'?' - WIDTHS_FIRST = .Close,
	')' - WIDTHS_FIRST = .Close,
	']' - WIDTHS_FIRST = .Close,
	'}' - WIDTHS_FIRST = .Close,
}

// True for a text that `widths_break` knows the line breaks of: words
// with one space between them, each some letters, digits, and signs
// that no line breaks at, with brackets that open before them and
// brackets that close and marks of a sentence after them. A word can
// have one "." or "," or ":" between two of its letters or digits
// ("12:30", "name.md"), and a "-" between two letters ("well-known") or two
// digits ("2026-12-05").
// The text system breaks such a text after its spaces and after such a
// "-", and in a word that is wider than the room (measured: the same
// lines as `paragraph_next_line` for the lines of random words in 17
// fonts, for each sign here, and not for each other sign of ASCII,
// which is why they are not here).
widths_breaks_known :: proc(s: string) -> bool {
	// What of a word was there: nothing, its start, its letters, its end.
	Part :: enum {
		None,
		Open,
		Word,
		Close,
	}
	part := Part.None
	for i in 0 ..< len(s) {
		c := int(s[i]) - WIDTHS_FIRST
		if c < 0 || c >= WIDTHS_COUNT {
			return false
		}
		switch BREAK_CLASSES[c] {
		case .Other:
			return false
		case .Space:
			// After a word, and not two.
			if part != .Word && part != .Close {
				return false
			}
			part = .None
		case .Open:
			if part != .None && part != .Open {
				return false
			}
			part = .Open
		case .Word:
			// One "." or "," or ":" in a word, with a letter or a digit
			// at its two sides ("12:30", "1,234.50", "name.md"), is no
			// place for a line break.
			if part == .Close && !(i >= 2 && (s[i - 1] == '.' || s[i - 1] == ',' || s[i - 1] == ':') && BREAK_CLASSES[int(s[i - 2]) - WIDTHS_FIRST] == .Word) {
				return false
			}
			part = .Word
		case .Close:
			if part != .Word && part != .Close {
				return false
			}
			part = .Close
		case .Hyphen:
			// Between two letters of a word ("well-known"), where a
			// line can end after it, or between two digits
			// ("2026-12-05"), where none can. Beside a sign, or between
			// a letter and a digit, the text system breaks at other
			// places.
			if part != .Word || i + 1 >= len(s) || !((is_letter(s[i - 1]) && is_letter(s[i + 1])) || (is_digit(s[i - 1]) && is_digit(s[i + 1]))) {
				return false
			}
		}
	}
	return part == .Word || part == .Close
}

// True for a letter of ASCII, and for a digit.
@(private)
is_letter :: proc(c: u8) -> bool {
	return (c | 0x20) >= 'a' && (c | 0x20) <= 'z'
}

@(private)
is_digit :: proc(c: u8) -> bool {
	return c >= '0' && c <= '9'
}

// How near to the width of its room a line can be in `widths_break`, in
// points: nearer, the text system can break it at another word.
@(private)
BREAK_NEAR :: 0.001

// The longest word, in bytes, that `widths_break` cuts at its
// characters when it is wider than its room. Each line of such a word
// reads the rest of the word, which is the square of its length for a
// narrow room: a longer word is shaped.
@(private)
BREAK_WORD_MOST :: 256

@(private)
end_kern :: #force_inline proc(s: string, each: []Advance, at: int) -> f64 {
	#no_bounds_check {
		return at < len(s) && (CUT_KEEPS_KERNING || s[at] == ' ') ? each[at].kern : 0
	}
}

// The line of a text that starts at byte `start` and fits in `width`,
// as `paragraph_next_line` gives it, with no shaping: its end, and its
// width without the space at its end. `s` is a text that
// `widths_breaks_known` is true for, and `each` has the numbers of its
// bytes (`widths_measure`). False for a line that must be shaped: a
// word ends as near to the end of the room as `BREAK_NEAR`, or the
// line would break in a word that was shaped as a whole (`Word`).
widths_break :: proc(s: string, each: []Advance, start: int, width: f64) -> (end: int, line_width: f64, ok: bool) {
	// The kerning of a pair is in the room of its first character: the
	// width of a line has the kerning of its last letter and the space
	// after it, and not the one of its first letter and the space
	// before it.
	x: f64
	end = start
	#no_bounds_check for i := start; i < len(s); {
		word := x
		j := i
		// The piece ends at a space, or after a "-" that a letter comes
		// after: a line can end there too, with no space.
		hyphen := false
		for ; j < len(s) && s[j] != ' '; j += 1 {
			word += each[j].single + (j > start ? each[j].kern : 0)
			// A "-" is between two letters or two digits
			// (`widths_breaks_known`); a line ends after it only
			// before a letter.
			if s[j] == '-' && is_letter(s[j + 1]) {
				// Not in a word that was shaped as a whole.
				if each[j].fixed || each[j + 1].fixed {
					return 0, 0, false
				}
				hyphen = true
				j += 1
				break
			}
		}
		with := word + end_kern(s, each, j)
		if abs(with - width) < BREAK_NEAR {
			return 0, 0, false
		}
		if with > width {
			// A very long word that is cut at its characters is read
			// to its end for each of its lines: it is shaped.
			if end == start && j - start > BREAK_WORD_MOST {
				return 0, 0, false
			}
			break
		}
		line_width = with
		end = j < len(s) && !hyphen ? j + 1 : j
		x = j < len(s) && !hyphen ? with + each[j].single : word
		i = end
	}
	if end > start {
		return end, line_width, true
	}
	// The first word is wider than the room: the line is as many of its
	// characters as fit, one at least.
	x = 0
	#no_bounds_check for end < len(s) && s[end] != ' ' {
		to := x + each[end].single + (end > start ? each[end].kern : 0)
		with := to + end_kern(s, each, end + 1)
		if abs(with - width) < BREAK_NEAR {
			return 0, 0, false
		}
		if with > width && end > start {
			break
		}
		x, line_width = to, with
		end += 1
	}
	// Not with an end in the word beside a byte that no line ends
	// beside (`Advance.fixed`), and not after such an end.
	#no_bounds_check {
		in_word :: proc(s: string, each: []Advance, at: int) -> bool {
			return at > 0 && at < len(s) && s[at] != ' ' && s[at - 1] != ' ' && (each[at].fixed || each[at - 1].fixed)
		}
		if each[start].fixed || in_word(s, each, start) || in_word(s, each, end) {
			return 0, 0, false
		}
	}
	return end, line_width, true
}
