// The modes and the patterns that grammars share: a port of
// `src/lib/modes.js` of the upstream. A grammar gets them as `shared`,
// and its procedure reads like the function of the
// upstream.
package syntax

// The shared modes. Each grammar gets its own set: its modes are in the
// memory of that grammar.
Common :: struct {
	BACKSLASH_ESCAPE:     ^Mode,
	APOS_STRING_MODE:     ^Mode,
	QUOTE_STRING_MODE:    ^Mode,
	C_LINE_COMMENT_MODE:  ^Mode,
	C_BLOCK_COMMENT_MODE: ^Mode,
	HASH_COMMENT_MODE:    ^Mode,
	NUMBER_MODE:          ^Mode,
	C_NUMBER_MODE:        ^Mode,
	REGEXP_MODE:          ^Mode,
	TITLE_MODE:           ^Mode,
	UNDERSCORE_TITLE_MODE: ^Mode,
}

common :: proc() -> ^Common {
	shared := new(Common)
	shared.BACKSLASH_ESCAPE = mode({begin = {match = backslash_escape, first = set("\\\\")}})
	shared.APOS_STRING_MODE = mode({scope = {.String}, begin = lit("'"), end = lit("'"), illegal = lit("\n"), contains = list(shared.BACKSLASH_ESCAPE)})
	shared.QUOTE_STRING_MODE = mode({scope = {.String}, begin = lit("\""), end = lit("\""), illegal = lit("\n"), contains = list(shared.BACKSLASH_ESCAPE)})
	shared.C_LINE_COMMENT_MODE = COMMENT(lit("//"), LINE_END)
	shared.C_BLOCK_COMMENT_MODE = COMMENT(lit("/*"), lit("*/"))
	shared.HASH_COMMENT_MODE = COMMENT(lit("#"), LINE_END)
	shared.NUMBER_MODE = mode({scope = {.Number}, begin = {match = number_re, before = .Word, first = set("\\d")}})
	shared.C_NUMBER_MODE = mode({scope = {.Number}, begin = {match = c_number_re, first = set("\\-\\d.")}})
	shared.REGEXP_MODE = mode(
		{
			scope = {.Regexp},
			begin = {match = regexp_begin, first = set("/")},
			end = {match = regexp_end, first = set("/")},
			contains = list(shared.BACKSLASH_ESCAPE, mode({begin = lit("["), end = lit("]"), contains = list(shared.BACKSLASH_ESCAPE)})),
		},
	)
	shared.TITLE_MODE = mode({scope = {.Title}, begin = {match = ident_re, first = set("a-zA-Z")}})
	shared.UNDERSCORE_TITLE_MODE = mode({scope = {.Title}, begin = {match = underscore_ident_re, first = set("a-zA-Z_")}})
	return shared
}

// A pattern that is one text as it is written. The memory of the pattern
// is `context.allocator` (of the grammar that is built).
lit :: proc(word: string) -> Pattern {
	words := one(word)
	return {match = either_words, first = first_of_words(words), words = words}
}

// `$`: the end of a line or of the text, with no length.
line_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, at_line_end(text, at)
}

LINE_END :: Pattern{match = line_end, first = First{bytes = {1 << '\n' | 1 << '\r', 0, 0, 1 << (0xe2 - 192)}, end = true}}

// `IDENT_RE` (`[a-zA-Z]\w*`) from a place: where it ends; -1 for none.
ident_re_end :: #force_inline proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || !is_letter(text[at]) {
		return -1
	}
	return word_end(text, at + 1)
}

// `UNDERSCORE_IDENT_RE` (`[a-zA-Z_]\w*`) from a place: where it ends; -1
// for none.
underscore_ident_re_end :: #force_inline proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || !(is_letter(text[at]) || text[at] == '_') {
		return -1
	}
	return word_end(text, at + 1)
}

// `IDENT_RE`
ident_re :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = ident_re_end(text, at)
	return end >= 0 ? end : at, end >= 0
}

// `UNDERSCORE_IDENT_RE`
underscore_ident_re :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = underscore_ident_re_end(text, at)
	return end >= 0 ? end : at, end >= 0
}

// The start of `REGEXP_MODE`: `\/(?=[^/\n]*\/)`, a slash with one more
// in the rest of the line.
@(private = "file")
regexp_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '/' {
		return at, false
	}
	for i := at + 1; i < len(text); i += 1 {
		if text[i] == '/' {
			return at + 1, true
		}
		if text[i] == '\n' {
			m.work += i - at
			return at, false
		}
	}
	m.work += len(text) - at
	return at, false
}

// The end of `REGEXP_MODE`: `\/[gimuy]*`
@(private = "file")
regexp_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '/' {
		return at, false
	}
	end = at + 1
	for end < len(text) {
		switch text[end] {
		case 'g', 'i', 'm', 'u', 'y':
			end += 1
			continue
		}
		break
	}
	return end, true
}

// `NUMBER_RE`: `\b\d+(\.\d+)?`
number_re :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_digit(text[at]) || !word_boundary(text, at) {
		return at, false
	}
	end = at
	for end < len(text) && is_digit(text[end]) {
		end += 1
	}
	if end + 1 < len(text) && text[end] == '.' && is_digit(text[end + 1]) {
		end += 1
		for end < len(text) && is_digit(text[end]) {
			end += 1
		}
	}
	return end, true
}

// `C_NUMBER_RE`:
// `(-?)(\b0[xX][a-fA-F0-9]+|(\b\d+(\.\d*)?|\.\d+)([eE][-+]?\d+)?)`
// 0x..., 0..., decimal, float
c_number_re :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	start := at
	if start < len(text) && text[start] == '-' {
		// With no number after the sign there is none at the sign.
		start += 1
	}
	if start >= len(text) {
		return at, false
	}
	end = start
	if is_digit(text[start]) {
		if !word_boundary(text, start) {
			return at, false
		}
		if text[start] == '0' && start + 2 < len(text) && (text[start + 1] == 'x' || text[start + 1] == 'X') && is_hex(text[start + 2]) {
			end = start + 3
			for end < len(text) && is_hex(text[end]) {
				end += 1
			}
			return end, true
		}
		for end < len(text) && is_digit(text[end]) {
			end += 1
		}
		if end < len(text) && text[end] == '.' {
			end += 1
			for end < len(text) && is_digit(text[end]) {
				end += 1
			}
		}
	} else if text[start] == '.' && start + 1 < len(text) && is_digit(text[start + 1]) {
		end = start + 2
		for end < len(text) && is_digit(text[end]) {
			end += 1
		}
	} else {
		return at, false
	}
	if end < len(text) && (text[end] == 'e' || text[end] == 'E') {
		exponent := end + 1
		if exponent < len(text) && (text[exponent] == '-' || text[exponent] == '+') {
			exponent += 1
		}
		if exponent < len(text) && is_digit(text[exponent]) {
			end = exponent
			for end < len(text) && is_digit(text[end]) {
				end += 1
			}
		}
	}
	return end, true
}

// `RE_STARTERS_RE`:
// `!|!=|!==|%|%=|&|&&|&=|\*|\*=|\+|\+=|,|-|-=|/=|/|:|;|<<|<<=|<=|<|===|==|=|>>>=|>>=|>=|>>>|>>|>|\?|\[|\{|\(|\^|\^=|\||\|=|\|\||~`
// The first choice in this order that matches is the match: "!" and not
// "!=". The length of it; 0 for none.
re_starter_length :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return 0
	}
	switch text[at] {
	case '!', '%', '&', '*', '+', ',', '-', ':', ';', '?', '[', '{', '(', '^', '|', '~':
		return 1
	case '/':
		return has_at(text, at, "/=") ? 2 : 1
	case '<':
		return has_at(text, at, "<<") || has_at(text, at, "<=") ? 2 : 1
	case '=':
		return has_at(text, at, "===") ? 3 : has_at(text, at, "==") ? 2 : 1
	case '>':
		for choice in ([?]string{">>>=", ">>=", ">=", ">>>", ">>"}) {
			if has_at(text, at, choice) {
				return len(choice)
			}
		}
		return 1
	}
	return 0
}

// `MATCH_NOTHING_RE`, `\b\B`: an expression that matches at no place.
match_nothing :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	return at, false
}

MATCH_NOTHING :: Pattern{match = match_nothing}

// `BACKSLASH_ESCAPE`: `\\[\s\S]`, a backslash and the character after
// it, which can be the end of a line.
backslash_escape :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '\\' {
		return at, false
	}
	return at + 1 + char_length(text, at + 1), true
}

// The words that mark a note in a comment.
@(private = "file")
DOCTAGS := [?]string{"TODO", "FIXME", "NOTE", "BUG", "OPTIMIZE", "HACK", "XXX"}

// `(TODO|FIXME|NOTE|BUG|OPTIMIZE|HACK|XXX):`
@(private = "file")
doctag_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	fold := m.pattern.fold
	for word in DOCTAGS {
		if after := word_end_at(text, at, word, fold); after >= 0 && after < len(text) && text[after] == ':' {
			m.groups[1] = {at, after}
			return after + 1, true
		}
	}
	return at, false
}

// `[ ]*(?=(TODO|FIXME|NOTE|BUG|OPTIMIZE|HACK|XXX):)`
// The spaces before the word: they are needed in the match so that the
// rule of plain words below does not take them with the word. The answer
// is the same at each space of a run of spaces (what is after the run),
// and it is kept for the run.
@(private = "file")
doctag_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != ' ' {
		_, ok = doctag_end(text, at, m)
		return at, ok
	}
	owner := rawptr(doctag_begin)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	end = at
	for end < len(text) && text[end] == ' ' {
		end += 1
	}
	_, ok = doctag_end(text, end, m)
	memo_set(m, owner, text, at, end, end, ok)
	return ok ? end : at, ok
}

// The words of one and two letters of `ENGLISH_WORD`, in their order.
@(private = "file")
SHORT_WORDS := [?]string{"I", "a", "is", "so", "us", "to", "at", "if", "in", "it", "on"}

// The ends of the short forms: `(d|ve|re|ll|t|s|n)`.
@(private = "file")
SHORT_FORMS := [?]string{"d", "ve", "re", "ll", "t", "s", "n"}

// `[ ]+(` a word `[.]?[:]?([.][ ]|[ ])){3}`, where a word is
// `(?:I|a|is|so|us|to|at|if|in|it|on|[A-Za-z]+['](d|ve|re|ll|t|s|n)|[A-Za-z]+[-][a-z]+|[A-Za-z][a-z]{2,})`:
// three plain words in a row, which the upstream takes as a sign of a
// true comment. The rule has no scope: it only takes the words out of
// the way of the other rules.
@(private = "file")
english_words :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != ' ' {
		return at, false
	}
	// The answer is the same at each space of a run of spaces, and it is
	// kept for the run.
	owner := rawptr(english_words)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	// The spaces: all of them, as a word cannot start with a space.
	spaces := at
	for spaces < len(text) && text[spaces] == ' ' {
		spaces += 1
	}
	end, ok = english_word(text, spaces, 3, m.pattern.fold)
	memo_set(m, owner, text, at, spaces, end, ok)
	return ok ? end : at, ok
}

// `[A-Za-z]+`, or with `small` `[a-z]+`, from a place: where the
// letters end, and their number. In a language with no case the two are
// the same letters.
@(private = "file")
letters_end :: proc(text: string, at: int, small: bool, fold: Fold) -> (end: int, count: int) {
	end = at
	if fold == .None {
		for end < len(text) && (small ? text[end] >= 'a' && text[end] <= 'z' : is_letter(text[end])) {
			end += 1
		}
		return end, end - at
	}
	for {
		n := any_letter_fold_length(text, end, fold)
		if n == 0 {
			return
		}
		end += n
		count += 1
	}
}

// `left` words from a place, each with what follows a word. The choices
// are tried in the order of the expression, and a later choice is tried
// when the rest fails after an earlier one.
@(private = "file")
english_word :: proc(text: string, at: int, left: int, fold: Fold) -> (end: int, ok: bool) {
	if left == 0 {
		return at, true
	}
	first := fold == .None ? (at < len(text) && is_letter(text[at]) ? 1 : 0) : any_letter_fold_length(text, at, fold)
	if first == 0 {
		return at, false
	}
	for word in SHORT_WORDS {
		if after := word_end_at(text, at, word, fold); after >= 0 {
			if end, ok = after_english_word(text, after, left, fold); ok {
				return
			}
		}
	}
	// `[A-Za-z]+`: all the letters, as what comes after is not a letter.
	letters, _ := letters_end(text, at, false, fold)
	// `[A-Za-z]+['](d|ve|re|ll|t|s|n)`
	if letters < len(text) && text[letters] == '\'' {
		for form in SHORT_FORMS {
			if after := word_end_at(text, letters + 1, form, fold); after >= 0 {
				if end, ok = after_english_word(text, after, left, fold); ok {
					return
				}
			}
		}
	}
	// `[A-Za-z]+[-][a-z]+`: all the small letters after the dash, as what
	// comes after a word is not a letter.
	if letters < len(text) && text[letters] == '-' {
		small, count := letters_end(text, letters + 1, true, fold)
		if count > 0 {
			if end, ok = after_english_word(text, small, left, fold); ok {
				return
			}
		}
	}
	// `[A-Za-z][a-z]{2,}`
	small, count := letters_end(text, at + first, true, fold)
	if count >= 2 {
		if end, ok = after_english_word(text, small, left, fold); ok {
			return
		}
	}
	return at, false
}

// `[.]?[:]?([.][ ]|[ ])` after a word, and then the words that are left.
@(private = "file")
after_english_word :: proc(text: string, at: int, left: int, fold: Fold) -> (end: int, ok: bool) {
	for dots := at < len(text) && text[at] == '.' ? 1 : 0; dots >= 0; dots -= 1 {
		colon := at + dots
		for colons := colon < len(text) && text[colon] == ':' ? 1 : 0; colons >= 0; colons -= 1 {
			rest := colon + colons
			if has_at(text, rest, ". ") {
				if end, ok = english_word(text, rest + 2, left - 1, fold); ok {
					return
				}
			}
			if rest < len(text) && text[rest] == ' ' {
				if end, ok = english_word(text, rest + 1, left - 1, fold); ok {
					return
				}
			}
		}
	}
	return at, false
}

// `COMMENT`: a comment from `begin` to `end`, with the modes of
// `inside` first in it. Each comment marks the words of notes ("TODO:").
COMMENT :: proc(begin, end: Pattern, inside: ..^Mode) -> ^Mode {
	doctag := mode(
		{
			scope = {.Doctag},
			begin = {match = doctag_begin, first = set(" TFNBOHX")},
			end = {match = doctag_end, first = set("TFNBOHX"), groups = 1},
			flags = {.Exclude_Begin},
		},
	)
	words := mode({begin = {match = english_words, first = set(" ")}})
	return mode({scope = {.Comment}, begin = begin, end = end, contains = concat(inside, list(doctag, words))})
}

// `^#![ ]*\/`: the start of the first line of a script, which names the
// program that runs it.
@(private = "file")
shebang_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "#!") || !at_line_start(text, at) {
		return at, false
	}
	end = at + 2
	for end < len(text) && text[end] == ' ' {
		end += 1
	}
	if end >= len(text) || text[end] != '/' {
		return at, false
	}
	return end + 1, true
}

// `^#![ ]*\/.*\b(` the words of the pattern `)\b.*`: such a line that
// names one of some programs. The match is the whole line.
@(private = "file")
shebang_binary_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	after: int
	after, ok = shebang_begin(text, at, m)
	if !ok {
		return at, false
	}
	end = after
	for {
		n := dot_length(text, end)
		if n == 0 {
			break
		}
		end += n
	}
	for i in after ..< end {
		if !word_boundary(text, i) {
			continue
		}
		for word in m.pattern.words {
			if i + len(word) <= end && has_at(text, i, word) && word_boundary(text, i + len(word)) {
				return end, true
			}
		}
	}
	m.work += end - at
	return at, false
}

// `SHEBANG`: the first line of a script, to its end. With `binary`, only
// a line that names one of those programs. Only at the start of the text.
SHEBANG :: proc(binary: []string) -> ^Mode {
	begin := Pattern{match = shebang_begin, before = .Line, first = set("#")}
	if binary != nil {
		begin = Pattern{match = shebang_binary_begin, first = set("#"), words = binary, groups = 1}
	}
	return mode(
		{
			scope = {.Meta},
			begin = begin,
			end = LINE_END,
			on_begin = proc(text: string, index, end: int, m: ^Match, data: ^Mode_Data) -> (ignore: bool) {
				return index != 0
			},
		},
	)
}

// `END_SAME_AS_BEGIN`: the mode ends at the match of its `end` whose
// first group is the same text as the first group of its start.
END_SAME_AS_BEGIN :: proc(m: ^Mode) -> ^Mode {
	m.on_begin = proc(text: string, index, end: int, m: ^Match, data: ^Mode_Data) -> (ignore: bool) {
		data.begin_match = text[m.groups[1][0]:m.groups[1][1]]
		return false
	}
	m.on_end = proc(text: string, index, end: int, m: ^Match, data: ^Mode_Data) -> (ignore: bool) {
		return data.begin_match != text[m.groups[1][0]:m.groups[1][1]]
	}
	return m
}
