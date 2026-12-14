// What the matchers of the grammars are made of. The upstream writes each
// pattern of a grammar as a regular expression; the core has no engine
// for those, so here each pattern is a procedure that does what the
// expression does at one place of the text (`Matcher`). This file has
// the type of a matcher and the small parts that the expressions share:
// the classes of characters (`\w`, `\s`, `.`), the word boundary (`\b`),
// and the start and the end of a line (`^` and `$` with the flag `m`),
// each as the regular expressions of the web page's script engine read
// them.
//
// The text is UTF-8 and a place is a number of bytes. An expression of
// the upstream reads units of UTF-16; for a text that is well formed the
// two agree on where a character starts when a class takes the whole of
// a character, which each procedure here does.
package syntax

import "core:slice"

// The most groups that a pattern has (`Match.groups`).
GROUPS :: 10

// What a matcher found, other than the end of its match, and what it
// can read.
Match :: struct {
	// The pattern that is tried. A matcher that many patterns share reads
	// its words from here (`Pattern.words`).
	pattern: ^Pattern,
	// The groups of the pattern: the start and the end of each, in bytes
	// of the text that the matcher got; group 0 is not here (the engine
	// knows the match). A group that took no part is {-1, -1}. A pattern
	// that is written as a list of pieces (`Mode.begin_scopes`) gives the
	// range of piece `i` as group `i`, and no group of the inside of a
	// piece.
	groups:  [GROUPS][2]int,
	// The bytes that matchers read to no result, for the limit of work
	// (`WORK_FOR_A_BYTE`): a matcher that can read far and then fail adds
	// what it read.
	work:    int,
	// The last answers of the matchers that give one answer for a whole
	// range of places (`Memo`).
	memos:   [MEMOS]Memo,
	// The memo that the next answer takes the place of.
	oldest:  int,
	// An answer that is for the whole rest of a text, which no other
	// answer takes the place of (`has_closing_tag`).
	far:     Memo,
	// Answers with a place of their own each (`place_get`), which no
	// other answer takes the place of: for the matchers of a mode that
	// keeps more answers than `MEMOS`.
	places:  [PLACES]Memo,
}

// The number of answers with a place of their own: the kinds of links
// of a text with marks that go from one "](" to the next.
PLACES :: 3

// The answer that is kept in a place for a place of a text, if there is
// one.
place_get :: #force_inline proc "contextless" (m: ^Match, place: int, text: string, at: int) -> (end: int, ok: bool, known: bool) {
	memo := &m.places[place]
	if memo.text == raw_data(text) && at >= memo.from && at < memo.to {
		return memo.end, memo.ok, true
	}
	return 0, false, false
}

place_set :: #force_inline proc "contextless" (m: ^Match, place: int, text: string, from, to: int, end: int, ok: bool) {
	m.places[place] = {text = raw_data(text), from = from, to = to, end = end, ok = ok}
}

// The number of answers that are kept. A mode has few matchers that keep
// one (a comment has two, which are tried at the same places in turns;
// the first mode of a script has three).
MEMOS :: 4

// An answer that a matcher keeps: for each place from `from` to before
// `to` of the text `text`, the matcher `owner` gives `ok` and `end`. An
// expression that starts with a run of characters and has no boundary
// before it is tried at each place of the run and reads to the end of
// the run each time; with the answer kept, the run is read one time, and
// the time of the engine grows with the length of the text and not with
// the square of the length of a run.
Memo :: struct {
	owner:    rawptr,
	text:     rawptr,
	from, to: int,
	end:      int,
	ok:       bool,
}

// The answer that a matcher kept for a place, if it has one.
memo_get :: #force_inline proc "contextless" (m: ^Match, owner: rawptr, text: string, at: int) -> (end: int, ok: bool, known: bool) {
	for &memo in m.memos {
		if memo.owner == owner && memo.text == raw_data(text) && at >= memo.from && at < memo.to {
			return memo.end, memo.ok, true
		}
	}
	return 0, false, false
}

memo_set :: #force_inline proc "contextless" (m: ^Match, owner: rawptr, text: string, from, to: int, end: int, ok: bool) {
	for &memo in m.memos {
		if memo.owner == owner {
			memo = {owner = owner, text = raw_data(text), from = from, to = to, end = end, ok = ok}
			return
		}
	}
	m.memos[m.oldest] = {owner = owner, text = raw_data(text), from = from, to = to, end = end, ok = ok}
	m.oldest = (m.oldest + 1) % MEMOS
}

// Tries a pattern at the byte `at` of `text`: the end of the match, and
// whether there is a match. The match starts at `at` and nowhere else. A
// matcher reads the text before `at` only for what an expression can see
// there (`\b`, `^`, a look behind).
Matcher :: #type proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool)

// The bytes that a match of a pattern can start with, and whether the
// pattern can match at the end of the text (with no byte). The engine
// tries a pattern only where the byte is in the set, so a set that is too
// small loses matches, and a set that is too large costs only time.
First :: struct {
	bytes: [4]u64,
	end:   bool,
}

// What an expression asks of the place before its match, when it starts
// with that: the engine reads the byte before a place and does not try
// the pattern where the answer is no. As with `First`, a pattern that
// says less than it could costs only time, and one that says more loses
// matches.
Before :: enum u8 {
	Anywhere,
	// `^`: at the start of the text, or after the end of a line.
	Line,
	// `\b`: not between two word characters of ASCII, which are word
	// characters for each kind of expression.
	Word,
}

// The bytes that a match of a pattern can have as its second byte, for a
// pattern whose first byte says little (an expression that starts with
// `.?`): a match starts with a byte of `sure`, or its second byte is in
// `bytes`.
Second :: struct {
	sure:  First,
	bytes: First,
}

// A pattern of a grammar: `begin`, `end`, `match`, `illegal`, or the
// pattern of keywords. With no matcher it is "not given".
Pattern :: struct {
	match:  Matcher,
	first:  First,
	// Where the engine does not try the pattern, with a byte of `first`
	// there too.
	before: Before,
	// Nil: nothing is known of the second byte.
	second: ^Second,
	// The words of a matcher that reads them (`begin_keywords_match`,
	// `either_words`).
	words:  []string,
	// The words of a matcher that reads them by their first byte
	// (`bounded_words`).
	index:  ^Word_Index,
	// The number of groups of the expression: the groups of the patterns
	// after it in a list of ends are numbered after these
	// (`Mode.terminator_end`).
	groups: int,
	// How the pattern reads letters. The compile step sets it from the
	// language of the pattern (`Mode.case_insensitive`); a matcher that
	// more than one language uses reads it.
	fold:   Fold,
}

// How the patterns of a language read letters: the flags of its
// expressions in the upstream.
Fold :: enum u8 {
	// As they are written.
	None,
	// The flag `i`: a letter of ASCII is the same in its two cases. A
	// letter that is not ASCII is never the same as one of ASCII.
	ASCII,
	// The flags `i` and `u`: as `ASCII`, and two letters that are not
	// ASCII are the same as a letter of ASCII: U+017F (the long s) is
	// "s", and U+212A (the sign of the kelvin) is "k". They are word
	// characters too (`\w`, `\b`).
	Unicode,
}

// A letter of ASCII in its small form; each other byte as it is.
lower :: #force_inline proc "contextless" (b: u8) -> u8 {
	return b >= 'A' && b <= 'Z' ? b + 32 : b
}

// The letter of ASCII that the character at a place is the same as with
// `Fold.Unicode`, and the length of the character: "s" for U+017F (the
// long s), "k" for U+212A (the sign of the kelvin). 0 and 0 for each
// other character.
fold_letter_at :: #force_inline proc "contextless" (text: string, at: int) -> (letter: u8, n: int) {
	if at + 1 < len(text) && text[at] == 0xc5 && text[at + 1] == 0xbf {
		return 's', 2
	}
	if at + 2 < len(text) && text[at] == 0xe2 && text[at + 1] == 0x84 && text[at + 2] == 0xaa {
		return 'k', 3
	}
	return 0, 0
}

// The length of the letter of ASCII `letter` (in its small form) at a
// place, in a language with no case: 1 for the letter in one of its
// cases, the length of a letter that is the same with `Fold.Unicode`,
// and 0 for none.
letter_fold_length :: #force_inline proc "contextless" (text: string, at: int, letter: u8, fold: Fold) -> int {
	if at >= len(text) {
		return 0
	}
	b := text[at]
	if b < 0x80 {
		return lower(b) == letter ? 1 : 0
	}
	if fold == .Unicode {
		if same, n := fold_letter_at(text, at); same == letter {
			return n
		}
	}
	return 0
}

// `[a-z]` in a language with no case: the length of the letter at a
// place, 0 for none.
any_letter_fold_length :: #force_inline proc "contextless" (text: string, at: int, fold: Fold) -> int {
	if at >= len(text) {
		return 0
	}
	b := text[at]
	if b < 0x80 {
		return is_letter(b) ? 1 : 0
	}
	if fold == .Unicode {
		_, n := fold_letter_at(text, at)
		return n
	}
	return 0
}

// `\w` in a language whose patterns read letters as `fold` says: the
// length of the word character at a place, 0 for none.
word_fold_length :: #force_inline proc "contextless" (text: string, at: int, fold: Fold) -> int {
	if at >= len(text) {
		return 0
	}
	if is_word(text[at]) {
		return 1
	}
	return fold == .Unicode && text[at] >= 0x80 ? any_letter_fold_length(text, at, fold) : 0
}

// `\b` with `Fold.Unicode`.
word_boundary_fold :: #force_inline proc "contextless" (text: string, at: int, fold: Fold) -> bool {
	if fold != .Unicode {
		return word_boundary(text, at)
	}
	return word_boundary_unicode(text, at)
}

@(private = "file")
word_boundary_unicode :: proc "contextless" (text: string, at: int) -> bool {
	fold := Fold.Unicode
	before := at > 0 && is_word(text[at - 1])
	if !before && at >= 2 {
		// The character before the place is one of two or of three bytes.
		_, long_s := fold_letter_at(text, at - 2)
		_, kelvin := fold_letter_at(text, max(at - 3, 0))
		before = long_s == 2 || (at >= 3 && kelvin == 3)
	}
	return before != (word_fold_length(text, at, fold) > 0)
}

// Where `word` ends at a place, as the pattern reads letters; -1 for
// none. With a fold, a letter of `word` in either case is a letter with
// no case.
word_end_at :: #force_inline proc "contextless" (text: string, at: int, word: string, fold: Fold) -> int {
	if fold == .None {
		return has_at(text, at, word) ? at + len(word) : -1
	}
	return fold_end(text, at, word, fold)
}

// The same when letters have no case (`fold` is not `None`).
fold_end :: proc "contextless" (text: string, at: int, word: string, fold: Fold) -> int {
	i := at
	for k in 0 ..< len(word) {
		c := lower(word[k])
		if c >= 'a' && c <= 'z' {
			n := letter_fold_length(text, i, c, fold)
			if n == 0 {
				return -1
			}
			i += n
		} else {
			if i >= len(text) || text[i] != c {
				return -1
			}
			i += 1
		}
	}
	return i
}

// The set of first bytes of a pattern of a language with no case: each
// letter in its two cases, and the first bytes of the letters that are
// the same as "s" and "k" with `Fold.Unicode`.
fold_first :: proc(first: First, fold: Fold) -> First {
	if fold == .None {
		return first
	}
	out := first
	for c in u8('a') ..= 'z' {
		upper := c - 32
		if first_has(&out, c) || first_has(&out, upper) {
			out.bytes[c >> 6] |= 1 << uint(c & 63)
			out.bytes[upper >> 6] |= 1 << uint(upper & 63)
		}
	}
	if fold == .Unicode {
		if first_has(&out, 's') {
			out.bytes[0xc5 >> 6] |= 1 << uint(0xc5 & 63)
		}
		if first_has(&out, 'k') {
			out.bytes[0xe2 >> 6] |= 1 << uint(0xe2 & 63)
		}
	}
	return out
}

// A pattern that can start with any byte, and at the end of the text.
ANY :: First{bytes = {max(u64), max(u64), max(u64), max(u64)}, end = true}

// A set of first bytes from a short text: each byte is in the set, "a-z"
// is a range, and after a backslash: `w` the word characters, `d` the
// digits, `s` the first bytes of white space, `n` the first bytes of the
// ends of a line, `u` each first byte of a character that is not ASCII,
// `z` the end of the text, and any other byte itself ("\\-", "\\\\").
set :: proc(spec: string) -> (first: First) {
	add :: proc(first: ^First, from, to: u8) {
		for b in int(from) ..= int(to) {
			first.bytes[b >> 6] |= 1 << uint(b & 63)
		}
	}
	for i := 0; i < len(spec); i += 1 {
		c := spec[i]
		if c == '\\' && i + 1 < len(spec) {
			i += 1
			switch spec[i] {
			case 'w':
				add(&first, 'a', 'z')
				add(&first, 'A', 'Z')
				add(&first, '0', '9')
				add(&first, '_', '_')
			case 'd':
				add(&first, '0', '9')
			case 's':
				add(&first, '\t', '\r')
				add(&first, ' ', ' ')
				// The white space that is not ASCII starts with one of these.
				for b in ([?]u8{0xc2, 0xe1, 0xe2, 0xe3, 0xef}) {
					add(&first, b, b)
				}
			case 'n':
				add(&first, '\n', '\n')
				add(&first, '\r', '\r')
				add(&first, 0xe2, 0xe2)
			case 'u':
				add(&first, 0xc0, 0xff)
			case 'z':
				first.end = true
			case:
				add(&first, spec[i], spec[i])
			}
			continue
		}
		if i + 2 < len(spec) && spec[i + 1] == '-' {
			add(&first, c, spec[i + 2])
			i += 2
			continue
		}
		add(&first, c, c)
	}
	return first
}

// The two sets as one.
either_first :: proc(a, b: First) -> First {
	return {bytes = {a.bytes[0] | b.bytes[0], a.bytes[1] | b.bytes[1], a.bytes[2] | b.bytes[2], a.bytes[3] | b.bytes[3]}, end = a.end || b.end}
}

// Whether a byte is in a set.
first_has :: #force_inline proc "contextless" (first: ^First, b: u8) -> bool {
	return first.bytes[b >> 6] & (1 << uint(b & 63)) != 0
}

// `\w`: a word character. Only ASCII, as an expression with no flag `u`
// and with it has it.
is_word :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
}

// `\d`.
is_digit :: #force_inline proc "contextless" (b: u8) -> bool {
	return b >= '0' && b <= '9'
}

// `[a-zA-Z]`.
is_letter :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z')
}

// `[a-fA-F0-9]`.
is_hex :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= '0' && b <= '9') || (b >= 'a' && b <= 'f') || (b >= 'A' && b <= 'F')
}

// The digits of a base.
Digits :: enum u8 {
	Decimal,
	Hex,
	Octal,
	Binary,
}

is_digit_of :: #force_inline proc "contextless" (b: u8, kind: Digits) -> bool {
	switch kind {
	case .Decimal:
		return is_digit(b)
	case .Hex:
		return is_hex(b)
	case .Octal:
		return b >= '0' && b <= '7'
	case .Binary:
		return b == '0' || b == '1'
	}
	return false
}

// The digits that the letter of a base names ("x", "o", "b"); those of
// ten for another letter.
digits_of_letter :: #force_inline proc "contextless" (letter: u8) -> Digits {
	switch letter {
	case 'x':
		return .Hex
	case 'o':
		return .Octal
	case 'b':
		return .Binary
	}
	return .Decimal
}

// `(_?D)*` from a place, where `D` is a digit of a base and "_" the mark
// between two digits (`separator`): where it ends.
more_digits_end :: #force_inline proc "contextless" (text: string, at: int, kind: Digits, separator: u8 = '_') -> int {
	end := at
	for end < len(text) {
		if is_digit_of(text[end], kind) {
			end += 1
		} else if text[end] == separator && end + 1 < len(text) && is_digit_of(text[end + 1], kind) {
			end += 2
		} else {
			break
		}
	}
	return end
}

// `(_*D)*` from a place: where it ends.
more_digit_runs_end :: #force_inline proc "contextless" (text: string, at: int, kind: Digits) -> int {
	end := at
	for i := at; i < len(text); i += 1 {
		if is_digit_of(text[i], kind) {
			end = i + 1
		} else if text[i] != '_' {
			break
		}
	}
	return end
}

// `[D_]*` from a place: where it ends.
digits_and_marks_end :: #force_inline proc "contextless" (text: string, at: int, kind: Digits) -> int {
	end := at
	for end < len(text) && (is_digit_of(text[end], kind) || text[end] == '_') {
		end += 1
	}
	return end
}

// `\w*` from a place: where the word characters end.
word_end :: #force_inline proc "contextless" (text: string, at: int) -> int {
	end := at
	for end < len(text) && is_word(text[end]) {
		end += 1
	}
	return end
}

// `\b` at a place: one side is a word character and the other is not.
word_boundary :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	before := at > 0 && is_word(text[at - 1])
	after := at < len(text) && is_word(text[at])
	return before != after
}

// The length of the end of a line at a place, 0 for none: the characters
// that `.` does not take and that `^` and `$` stand beside (line feed,
// carriage return, U+2028, U+2029).
line_end_length :: #force_inline proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return 0
	}
	switch text[at] {
	case '\n', '\r':
		return 1
	case 0xe2:
		if at + 2 < len(text) && text[at + 1] == 0x80 && (text[at + 2] == 0xa8 || text[at + 2] == 0xa9) {
			return 3
		}
	}
	return 0
}

// `$` with the flag `m`: the end of the text, or the end of a line.
at_line_end :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	return at >= len(text) || line_end_length(text, at) > 0
}

// `^` with the flag `m`: the start of the text, or the start of a line.
at_line_start :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	if at == 0 {
		return true
	}
	switch text[at - 1] {
	case '\n', '\r':
		return true
	case 0xa8, 0xa9:
		return at >= 3 && text[at - 2] == 0x80 && text[at - 3] == 0xe2
	}
	return false
}

// The length of the character at a place: 1 to 4 bytes, and not past the
// end of the text. 0 at the end.
char_length :: #force_inline proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return 0
	}
	b := text[at]
	n := 1
	switch {
	case b < 0xc0:
		n = 1
	case b < 0xe0:
		n = 2
	case b < 0xf0:
		n = 3
	case:
		n = 4
	}
	return min(n, len(text) - at)
}

// `.`: the length of the character at a place when it is not the end of
// a line; 0 for no match.
dot_length :: #force_inline proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || line_end_length(text, at) > 0 {
		return 0
	}
	return char_length(text, at)
}

// `\s`: the length of the white space character at a place; 0 for none.
// White space is the ASCII kinds, the ends of a line, and the spaces of
// Unicode (U+00A0, U+1680, U+2000 to U+200A, U+202F, U+205F, U+3000,
// U+FEFF).
space_length :: #force_inline proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return 0
	}
	b := text[at]
	if b < 0x80 {
		return (b >= '\t' && b <= '\r') || b == ' ' ? 1 : 0
	}
	return wide_space_length(text, at)
}

@(private = "file")
wide_space_length :: proc "contextless" (text: string, at: int) -> int {
	rest := len(text) - at
	switch text[at] {
	case 0xc2:
		if rest >= 2 && text[at + 1] == 0xa0 {
			return 2
		}
	case 0xe1:
		if rest >= 3 && text[at + 1] == 0x9a && text[at + 2] == 0x80 {
			return 3
		}
	case 0xe2:
		if rest >= 3 {
			c, d := text[at + 1], text[at + 2]
			if c == 0x80 && ((d >= 0x80 && d <= 0x8a) || d == 0xa8 || d == 0xa9 || d == 0xaf) {
				return 3
			}
			if c == 0x81 && d == 0x9f {
				return 3
			}
		}
	case 0xe3:
		if rest >= 3 && text[at + 1] == 0x80 && text[at + 2] == 0x80 {
			return 3
		}
	case 0xef:
		if rest >= 3 && text[at + 1] == 0xbb && text[at + 2] == 0xbf {
			return 3
		}
	}
	return 0
}

// `\s*` from a place: where the white space ends.
skip_spaces :: proc "contextless" (text: string, at: int) -> int {
	i := at
	for {
		n := space_length(text, i)
		if n == 0 {
			return i
		}
		i += n
	}
}

// `\s+`
spaces :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = skip_spaces(text, at)
	return end, end > at
}

// `\s`
one_space :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	n := space_length(text, at)
	return at + n, n > 0
}

// `\S+` from a place: where the characters that are no white space end.
non_spaces_end :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for end < len(text) && space_length(text, end) == 0 {
		end += char_length(text, end)
	}
	return end
}

// `\S+`
non_spaces :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = non_spaces_end(text, at)
	return end, end > at
}

// The set of first bytes of `\S`: each byte that is not white space of
// ASCII (a character of more bytes can be a space; the matcher looks).
non_space_first :: proc() -> First {
	first := ANY
	first.end = false
	for b in ([?]u8{'\t', '\n', '\v', '\f', '\r', ' '}) {
		first.bytes[b >> 6] &~= 1 << uint(b & 63)
	}
	return first
}

// `\$\w+`
subst_variable :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '$' || !is_word(text[at + 1]) {
		return at, false
	}
	end = word_end(text, at + 2)
	return end, true
}

// `\S`
not_space :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || space_length(text, at) > 0 {
		return at, false
	}
	return at + char_length(text, at), true
}

// `\(\s*\)`
empty_parens :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '(' {
		return at, false
	}
	end = skip_spaces(text, at + 1)
	if end < len(text) && text[end] == ')' {
		return end + 1, true
	}
	m.work += end - at
	return at, false
}

// `[\w.]+`
words_and_dots :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	for end < len(text) && (is_word(text[end]) || text[end] == '.') {
		end += 1
	}
	return end, end > at
}

// `@[A-Za-z]+`: the word of a note in a comment of documentation.
at_letters :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '@' || !is_letter(text[at + 1]) {
		return at, false
	}
	end = at + 2
	for end < len(text) && is_letter(text[end]) {
		end += 1
	}
	return end, true
}

// Whether the text has `word` at a place.
has_at :: #force_inline proc "contextless" (text: string, at: int, word: string) -> bool {
	return at + len(word) <= len(text) && text[at:at + len(word)] == word
}

// `\B|\b`: the pattern that the compile step gives a mode with no `begin`
// or no `end`. It matches at each place, with no length.
anywhere :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, true
}

ANYWHERE :: Pattern{match = anywhere, first = ANY}

// `\w+`: the pattern of keywords of a mode that gives none.
word_run :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = word_end(text, at)
	if m.pattern.fold == .Unicode {
		for {
			n := word_fold_length(text, end, .Unicode)
			if n == 0 {
				break
			}
			end += n
		}
	}
	return end, end > at
}

// One of the words of the pattern, the first in their order that the text
// has at the place: `(?:a|b|c)`. For a pattern with nothing after the
// words; a pattern that goes on after them must try the next word when
// the rest fails, so it has a matcher of its own.
either_words :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	fold := m.pattern.fold
	if fold == .None {
		for word in m.pattern.words {
			if has_at(text, at, word) {
				return at + len(word), true
			}
		}
		return at, false
	}
	for word in m.pattern.words {
		if end = fold_end(text, at, word, fold); end >= 0 {
			return end, true
		}
	}
	return at, false
}

// The set of the first bytes of some words.
first_of_words :: proc(words: []string) -> (first: First) {
	for word in words {
		if len(word) == 0 {
			first = ANY
		} else {
			first.bytes[word[0] >> 6] |= 1 << uint(word[0] & 63)
		}
	}
	return first
}

// `[{;=]`: one of the bytes of the word of the pattern.
one_of_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at < len(text) {
		for b in transmute([]u8)m.pattern.words[0] {
			if b == text[at] {
				return at + 1, true
			}
		}
	}
	return at, false
}

// A pattern that is one of some characters of ASCII (`[{;=]`), in the
// memory of the grammar.
one_of :: proc(characters: string) -> Pattern {
	first: First
	for b in transmute([]u8)characters {
		first.bytes[b >> 6] |= 1 << uint(b & 63)
	}
	return {match = one_of_match, first = first, words = one(characters)}
}

// The character at a place and its length in bytes. For a text that is
// well formed; bytes that are no character give -1 and the length 1.
rune_at :: proc "contextless" (text: string, at: int) -> (r: rune, n: int) {
	if at >= len(text) {
		return -1, 0
	}
	b := text[at]
	rest := len(text) - at
	switch {
	case b < 0x80:
		return rune(b), 1
	case b >= 0xc2 && b < 0xe0 && rest >= 2:
		return rune(b & 0x1f) << 6 | rune(text[at + 1] & 0x3f), 2
	case b >= 0xe0 && b < 0xf0 && rest >= 3:
		return rune(b & 0x0f) << 12 | rune(text[at + 1] & 0x3f) << 6 | rune(text[at + 2] & 0x3f), 3
	case b >= 0xf0 && b < 0xf8 && rest >= 4:
		return rune(b & 0x07) << 18 | rune(text[at + 1] & 0x3f) << 12 | rune(text[at + 2] & 0x3f) << 6 | rune(text[at + 3] & 0x3f), 4
	}
	return -1, 1
}

// A slice of one text, in the memory of the grammar: the words of a
// pattern whose matcher reads one text from them.
one :: proc(word: string) -> []string {
	return words(word)
}

// Some words as a slice, and some texts as one text, in the memory of
// the grammar.
words :: proc(of: ..string) -> []string {
	return slice.clone(of)
}

join :: proc(parts: ..string) -> string {
	n := 0
	for part in parts {
		n += len(part)
	}
	out := make([]u8, n)
	at := 0
	for part in parts {
		at += copy(out[at:], part)
	}
	return string(out)
}

// The words of an expression `(a|b|c)` in their order, with the words
// that start with the same byte together: only words with the same
// first byte can match at the same place, so the first of those in the
// order of the expression is the match. A list of some hundred words is
// then tried a few words at a place.
Word_Index :: struct {
	words: []string,
	// For each first byte, the words `words[from:to]`.
	range: [256][2]u16,
}

// The index of some words, in the memory of the grammar. With `fold`
// the first byte of a word is its small letter.
word_index :: proc(words: []string, fold := false) -> ^Word_Index {
	index := new(Word_Index)
	index.words = make([]string, len(words))
	assert(len(words) <= int(max(u16)))
	first_of :: #force_inline proc(word: string, fold: bool) -> u8 {
		return len(word) > 0 ? (fold ? lower(word[0]) : word[0]) : 0
	}
	// The number of words of each first byte, then where the words of
	// each byte start, then each word at the end of the words of its
	// byte so far: the words of a byte keep their order.
	count: [256]int
	for word in words {
		count[first_of(word, fold)] += 1
	}
	n := 0
	for b in 0 ..< 256 {
		index.range[b] = {u16(n), u16(n)}
		n += count[b]
	}
	for word in words {
		end := &index.range[first_of(word, fold)][1]
		index.words[end^] = word
		end^ += 1
	}
	return index
}

// The end of the first word of an index that the text has at a place,
// and with `boundary` that has `\b` after it; -1 for none.
indexed_word_end :: proc "contextless" (text: string, at: int, index: ^Word_Index, fold: Fold, boundary: bool) -> int {
	if at >= len(text) {
		return -1
	}
	b := fold != .None ? lower(text[at]) : text[at]
	for word in index.words[index.range[b][0]:index.range[b][1]] {
		end := word_end_at(text, at, word, fold)
		if end >= 0 && (!boundary || word_boundary(text, end)) {
			return end
		}
	}
	return -1
}

// `\b(` the words of the index of the pattern `)\b`
bounded_words :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	end = indexed_word_end(text, at, m.pattern.index, m.pattern.fold, true)
	return end >= 0 ? end : at, end >= 0
}

// The pattern `\b(` words `)\b`, in the memory of the grammar.
bounded :: proc(words: []string, fold := false) -> Pattern {
	return {match = bounded_words, before = .Word, first = first_of_words(words), index = word_index(words, fold)}
}

// Whether a character is in a table of ranges that are in order
// (`classes.odin`, `kws_swift.odin`).
in_table :: proc "contextless" (r: rune, table: [][2]rune) -> bool {
	low, high := 0, len(table)
	for low < high {
		middle := (low + high) / 2
		if r > table[middle][1] {
			low = middle + 1
		} else if r < table[middle][0] {
			high = middle
		} else {
			return true
		}
	}
	return false
}
