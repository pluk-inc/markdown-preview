// The grammar of Perl: a port of `src/languages/perl.js` of the
// upstream.
package syntax

@(private = "file")
KEYWORDS := [?]string {
	"abs", "accept", "alarm", "and", "atan2", "bind", "binmode", "bless", "break", "caller", "chdir",
	"chmod", "chomp", "chop", "chown", "chr", "chroot", "class", "close", "closedir", "connect",
	"continue", "cos", "crypt", "dbmclose", "dbmopen", "defined", "delete", "die", "do", "dump",
	"each", "else", "elsif", "endgrent", "endhostent", "endnetent", "endprotoent", "endpwent",
	"endservent", "eof", "eval", "exec", "exists", "exit", "exp", "fcntl", "field", "fileno", "flock",
	"for", "foreach", "fork", "format", "formline", "getc", "getgrent", "getgrgid", "getgrnam",
	"gethostbyaddr", "gethostbyname", "gethostent", "getlogin", "getnetbyaddr", "getnetbyname",
	"getnetent", "getpeername", "getpgrp", "getpriority", "getprotobyname", "getprotobynumber",
	"getprotoent", "getpwent", "getpwnam", "getpwuid", "getservbyname", "getservbyport", "getservent",
	"getsockname", "getsockopt", "given", "glob", "gmtime", "goto", "grep", "gt", "hex", "if",
	"index", "int", "ioctl", "join", "keys", "kill", "last", "lc", "lcfirst", "length", "link",
	"listen", "local", "localtime", "log", "lstat", "lt", "ma", "map", "method", "mkdir", "msgctl",
	"msgget", "msgrcv", "msgsnd", "my", "ne", "next", "no", "not", "oct", "open", "opendir", "or",
	"ord", "our", "pack", "package", "pipe", "pop", "pos", "print", "printf", "prototype", "push",
	"q|0", "qq", "quotemeta", "qw", "qx", "rand", "read", "readdir", "readline", "readlink",
	"readpipe", "recv", "redo", "ref", "rename", "require", "reset", "return", "reverse", "rewinddir",
	"rindex", "rmdir", "say", "scalar", "seek", "seekdir", "select", "semctl", "semget", "semop",
	"send", "setgrent", "sethostent", "setnetent", "setpgrp", "setpriority", "setprotoent",
	"setpwent", "setservent", "setsockopt", "shift", "shmctl", "shmget", "shmread", "shmwrite",
	"shutdown", "sin", "sleep", "socket", "socketpair", "sort", "splice", "split", "sprintf", "sqrt",
	"srand", "stat", "state", "study", "sub", "substr", "symlink", "syscall", "sysopen", "sysread",
	"sysseek", "system", "syswrite", "tell", "telldir", "tie", "tied", "time", "times", "tr",
	"truncate", "uc", "ucfirst", "umask", "undef", "unless", "unlink", "unpack", "unshift", "untie",
	"until", "use", "utime", "values", "vec", "wait", "waitpid", "wantarray", "warn", "when", "while",
	"write", "x|0", "xor", "y|0",
}

// `[$%@]`
@(private = "file")
is_sigil :: #force_inline proc "contextless" (b: u8) -> bool {
	return b == '$' || b == '%' || b == '@'
}

// `[$@]\{`
@(private = "file")
subst_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || !(text[at] == '$' || text[at] == '@') || text[at + 1] != '{' {
		return at, false
	}
	return at + 2, true
}

// `\s+:\s*\w+(\s*\(.*?\))?`: an attribute. The answer is the same at
// each character of the white space before the colon, and it is kept
// for the white space.
@(private = "file")
attr :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if space_length(text, at) == 0 {
		return at, false
	}
	owner := rawptr(attr)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	colon := skip_spaces(text, at)
	if colon >= len(text) || text[colon] != ':' {
		memo_set(m, owner, text, at, colon, 0, false)
		return at, false
	}
	name := skip_spaces(text, colon + 1)
	end = word_end(text, name)
	if end == name {
		memo_set(m, owner, text, at, colon, 0, false)
		return at, false
	}
	if paren := skip_spaces(text, end); paren < len(text) && text[paren] == '(' {
		i := paren + 1
		for {
			n := dot_length(text, i)
			if n == 0 {
				m.work += i - paren
				break
			}
			if text[i] == ')' {
				end = i + 1
				break
			}
			i += n
		}
	}
	memo_set(m, owner, text, at, colon, end, true)
	return end, true
}

// `\$\d`
@(private = "file")
var_digit :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '$' || !is_digit(text[at + 1]) {
		return at, false
	}
	return at + 2, true
}

// `(?![A-Za-z])(?![@$%])` at a place.
@(private = "file")
after_var :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	return at >= len(text) || !(is_letter(text[at]) || is_sigil(text[at]))
}

// `\w+(::\w*)*`, or with `strict` `\w+(::\w+)*`, and then `after_var`,
// from a place: where the name ends; -1 for none. When the text after
// all of the name does not fit, the expression gives characters of the
// last word back until a digit or "_" comes next, and then the last
// `::` and its word (a colon comes next then, which fits).
@(private = "file")
var_name_end :: proc(text: string, at: int, strict: bool, m: ^Match) -> int {
	end := word_end(text, at)
	if end == at {
		return -1
	}
	last_group := -1
	least := at + 1
	for has_at(text, end, "::") {
		word := end + 2
		after := word_end(text, word)
		if strict && after == word {
			break
		}
		last_group = end
		least = strict ? word + 1 : word
		end = after
	}
	if after_var(text, end) {
		return end
	}
	for shorter := end - 1; shorter >= least; shorter -= 1 {
		if after_var(text, shorter) {
			return shorter
		}
	}
	m.work += (end - least) / 8
	return last_group
}

// `[$%@](?!")(\^\w\b|#\w+(::\w+)*|\{\w+\}|\w+(::\w*)*)(?![A-Za-z])(?![@$%])`
// negative look-ahead tries to avoid matching patterns that are not
// Perl at all like $ident$, @ident@, etc.
@(private = "file")
var_named :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || !is_sigil(text[at]) {
		return at, false
	}
	name := at + 1
	end = -1
	switch text[name] {
	case '^':
		if name + 1 < len(text) && is_word(text[name + 1]) && !(name + 2 < len(text) && is_word(text[name + 2])) && after_var(text, name + 2) {
			end = name + 2
		}
	case '#':
		end = var_name_end(text, name + 1, true, m)
	case '{':
		close := word_end(text, name + 1)
		if close > name + 1 && close < len(text) && text[close] == '}' && after_var(text, close + 1) {
			end = close + 1
		}
	case:
		end = var_name_end(text, name, false, m)
	}
	return end < 0 ? at : end, end >= 0
}

// `[$%@](?!")[^\s\w{=]|\$=`
// Only $= is a special Perl variable and one can't declare @= or %=.
@(private = "file")
var_punctuation :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || !is_sigil(text[at]) {
		return at, false
	}
	switch b := text[at + 1]; b {
	case '"', '{':
		return at, false
	case '=':
		return at + 2, text[at] == '$'
	case:
		if is_word(b) || space_length(text, at + 1) > 0 {
			return at, false
		}
	}
	return at + 1 + char_length(text, at + 1), true
}

// `[0-9_]`
@(private = "file")
is_digit_or_bar :: #force_inline proc "contextless" (b: u8) -> bool {
	return is_digit(b) || b == '_'
}

// `0?\.[0-9][0-9_]+\b`
// decimal numbers: include the case where a number starts with a dot
// (eg. .9), and the leading 0? avoids mixing the first and second match
// on 0.x cases
@(private = "file")
number_fraction :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	dot := at
	if dot < len(text) && text[dot] == '0' {
		dot += 1
	}
	if dot + 2 >= len(text) || text[dot] != '.' || !is_digit(text[dot + 1]) || !is_digit_or_bar(text[dot + 2]) {
		return at, false
	}
	end = dot + 3
	for end < len(text) && is_digit_or_bar(text[end]) {
		end += 1
	}
	if end < len(text) && is_word(text[end]) {
		return at, false
	}
	return end, true
}

// `\bv?(0|[1-9][0-9_]*(\.[0-9_]+)?|[1-9][0-9_]*)\b`
// include the special versioned number (eg. v5.38). When a word
// character comes after the fraction, the number before the dot is the
// match.
@(private = "file")
number_decimal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !word_boundary(text, at) {
		return at, false
	}
	start := at
	if text[start] == 'v' {
		start += 1
	}
	if start >= len(text) || !is_digit(text[start]) {
		return at, false
	}
	if text[start] == '0' {
		end = start + 1
		return end < len(text) && is_word(text[end]) ? at : end, !(end < len(text) && is_word(text[end]))
	}
	whole := start + 1
	for whole < len(text) && is_digit_or_bar(text[whole]) {
		whole += 1
	}
	if whole < len(text) && text[whole] == '.' {
		end = whole + 1
		for end < len(text) && is_digit_or_bar(text[end]) {
			end += 1
		}
		if end > whole + 1 && !(end < len(text) && is_word(text[end])) {
			return end, true
		}
		return whole, true
	}
	if whole < len(text) && is_word(text[whole]) {
		return at, false
	}
	return whole, true
}

// `\b0[0-7][0-7_]*\b`, `\b0x[0-9a-fA-F][0-9a-fA-F_]*\b` and
// `\b0b[0-1][0-1_]*\b`: non-decimal numbers. The letter of the base is
// the word of the pattern ("o" for none).
@(private = "file")
number_based :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	base := m.pattern.words[0][0]
	if at + 1 >= len(text) || text[at] != '0' || !word_boundary(text, at) {
		return at, false
	}
	end = at + 1
	if base != 'o' {
		if text[end] != base {
			return at, false
		}
		end += 1
	}
	kind := digits_of_letter(base)
	if end >= len(text) || !is_digit_of(text[end], kind) {
		return at, false
	}
	end = digits_and_marks_end(text, end + 1, kind)
	if end < len(text) && is_word(text[end]) {
		return at, false
	}
	return end, true
}

// `q[qwxr]?\s*` and the opening sign of a string (the word of the
// pattern): `q[qwxr]?\s*\(` and the same with `\[`, `\{`, `\|` and `<`.
@(private = "file")
quote_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != 'q' {
		return at, false
	}
	end = at + 1
	switch text[end] {
	case 'q', 'w', 'x', 'r':
		end += 1
	}
	end = skip_spaces(text, end)
	if !has_at(text, end, m.pattern.words[0]) {
		return at, false
	}
	return end + 1, true
}

// `qw\s+q`
@(private = "file")
quote_words_q :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "qw") {
		return at, false
	}
	end = skip_spaces(text, at + 2)
	if end == at + 2 || end >= len(text) || text[end] != 'q' {
		return at, false
	}
	return end + 1, true
}

// `\{\w+\}`
@(private = "file")
braced_word :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '{' {
		return at, false
	}
	end = word_end(text, at + 1)
	if end == at + 1 || end >= len(text) || text[end] != '}' {
		return at, false
	}
	return end + 1, true
}

// `-?\w+\s*=>`: the word before a fat comma. The answer is the same at
// each character of the word, and it is kept for the word.
@(private = "file")
before_fat_comma :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	word := at
	if word < len(text) && text[word] == '-' {
		word += 1
	}
	if word >= len(text) || !is_word(text[word]) {
		return at, false
	}
	owner := rawptr(before_fat_comma)
	if kept_end, kept_ok, known := memo_get(m, owner, text, word); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	last := word_end(text, word + 1)
	arrow := skip_spaces(text, last)
	ok = has_at(text, arrow, "=>")
	end = arrow + 2
	memo_set(m, owner, text, word, last, end, ok)
	return ok ? end : at, ok
}

// `(\/\/|` `RE_STARTERS_RE` `|\b(split|return|print|reverse|grep)\b)\s*`:
// what can be before a regular expression.
@(private = "file")
regexp_container :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	n := has_at(text, at, "//") ? 2 : re_starter_length(text, at)
	if n == 0 {
		if !word_boundary(text, at) {
			return at, false
		}
		for word in ([?]string{"split", "return", "print", "reverse", "grep"}) {
			if has_at(text, at, word) && word_boundary(text, at + len(word)) {
				n = len(word)
				break
			}
		}
		if n == 0 {
			return at, false
		}
	}
	return skip_spaces(text, at + n), true
}

// `(?:\\.|[^\\\/])*?` and then the sign `close`, from a place: the
// place of the first `close` that is not after a backslash; -1 when the
// text before one cannot be the inside of a regular expression (a slash,
// a backslash before the end of a line) or there is none. With `open`,
// the sign `open` has to come right after `close` (the middle of a
// regular expression of two parts in pairs of signs: `)(`); a `close`
// with another character after it is of the inside.
@(private = "file")
regexp_part_end :: proc(text: string, at: int, close: u8, m: ^Match, open: u8 = 0) -> int {
	i := at
	for i < len(text) {
		b := text[i]
		if b == close && (open == 0 || (i + 1 < len(text) && text[i + 1] == open)) {
			return i
		}
		if b == '\\' {
			n := dot_length(text, i + 1)
			if n == 0 {
				break
			}
			i += 1 + n
			continue
		}
		if b == '/' {
			break
		}
		i += 1
	}
	// The work of the look is counted low, as it only compares bytes.
	m.work += (i - at) / 2
	return -1
}

// `REGEX_MODIFIERS`: `[dualxmsipngr]{0,12}` from a place: where it ends.
// aa and xx are valid, making max length 12
@(private = "file")
modifiers_end :: proc "contextless" (text: string, at: int) -> int {
	end := at
	loop: for end < len(text) && end < at + 12 {
		switch text[end] {
		case 'd', 'u', 'a', 'l', 'x', 'm', 's', 'i', 'p', 'n', 'g', 'r':
			end += 1
		case:
			break loop
		}
	}
	return end
}

// `REGEX_DELIMS`: `(!|\/|\||\?|'|"|#)`
@(private = "file")
is_regexp_delimiter :: #force_inline proc "contextless" (b: u8) -> bool {
	switch b {
	case '!', '/', '|', '?', '\'', '"', '#':
		return true
	}
	return false
}

// `(?:s|tr|y)` at a place: its length; 0 for none.
@(private = "file")
substitute_prefix :: #force_inline proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return 0
	}
	switch text[at] {
	case 's', 'y':
		return 1
	case 't':
		return has_at(text, at, "tr") ? 2 : 0
	}
	return 0
}

// `(?:m|qr)` at a place: its length; 0 for none.
@(private = "file")
match_prefix :: #force_inline proc "contextless" (text: string, at: int) -> int {
	if at < len(text) && text[at] == 'm' {
		return 1
	}
	return has_at(text, at, "qr") ? 2 : 0
}

// `PAIRED_DOUBLE_RE("s|tr|y", ...)` with one of `REGEX_DELIMS`:
// `(?:s|tr|y)(!|\/|\||\?|'|"|#)(?:\\.|[^\\\/])*?\1(?:\\.|[^\\\/])*?\1[dualxmsipngr]{0,12}`
// allow matching common delimiters
@(private = "file")
substitute_delimited :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	prefix := substitute_prefix(text, at)
	sign := at + prefix
	if prefix == 0 || sign >= len(text) || !is_regexp_delimiter(text[sign]) {
		return at, false
	}
	middle := regexp_part_end(text, sign + 1, text[sign], m)
	if middle < 0 {
		return at, false
	}
	last := regexp_part_end(text, middle + 1, text[sign], m)
	if last < 0 {
		return at, false
	}
	m.groups[1] = {sign, sign + 1}
	return modifiers_end(text, last + 1), true
}

// `PAIRED_DOUBLE_RE("s|tr|y", open, close)` with a pair of signs (the
// word of the pattern), for "()":
// `(?:s|tr|y)\((?:\\.|[^\\\/])*?\)\((?:\\.|[^\\\/])*?\)[dualxmsipngr]{0,12}`
// and then paired delmis
@(private = "file")
substitute_paired :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	pair := m.pattern.words[0]
	prefix := substitute_prefix(text, at)
	sign := at + prefix
	if prefix == 0 || sign >= len(text) || text[sign] != pair[0] {
		return at, false
	}
	middle := regexp_part_end(text, sign + 1, pair[1], m, pair[0])
	if middle < 0 {
		return at, false
	}
	last := regexp_part_end(text, middle + 2, pair[1], m)
	if last < 0 {
		return at, false
	}
	return modifiers_end(text, last + 1), true
}

// `PAIRED_RE("(?:m|qr)?", /\//, /\//)`:
// `(?:(?:m|qr)?)\/(?:\\.|[^\\\/])*?\/[dualxmsipngr]{0,12}`
// prefix is optional with /regex/
@(private = "file")
match_slashes :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	sign := at + match_prefix(text, at)
	if sign >= len(text) || text[sign] != '/' {
		return at, false
	}
	last := regexp_part_end(text, sign + 1, '/', m)
	if last < 0 {
		return at, false
	}
	return modifiers_end(text, last + 1), true
}

// `PAIRED_RE("m|qr", ...)` with one of `REGEX_DELIMS`:
// `(?:m|qr)(!|\/|\||\?|'|"|#)(?:\\.|[^\\\/])*?\1[dualxmsipngr]{0,12}`
// allow matching common delimiters
@(private = "file")
match_delimited :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	prefix := match_prefix(text, at)
	sign := at + prefix
	if prefix == 0 || sign >= len(text) || !is_regexp_delimiter(text[sign]) {
		return at, false
	}
	last := regexp_part_end(text, sign + 1, text[sign], m)
	if last < 0 {
		return at, false
	}
	m.groups[1] = {sign, sign + 1}
	return modifiers_end(text, last + 1), true
}

// `PAIRED_RE("m|qr", open, close)` with a pair of signs (the word of
// the pattern), for "()":
// `(?:m|qr)\((?:\\.|[^\\\/])*?\)[dualxmsipngr]{0,12}`
// allow common paired delmins
@(private = "file")
match_paired :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	pair := m.pattern.words[0]
	prefix := match_prefix(text, at)
	sign := at + prefix
	if prefix == 0 || sign >= len(text) || text[sign] != pair[0] {
		return at, false
	}
	last := regexp_part_end(text, sign + 1, pair[1], m)
	if last < 0 {
		return at, false
	}
	return modifiers_end(text, last + 1), true
}

// `(\s*\(.*?\))?[;{]`: the end of the head of a function, with its
// list of parameters when the sign comes right after the list. The
// answer is the same at each character of the white space before the
// list, and it is kept for the white space.
@(private = "file")
function_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	if text[at] == ';' || text[at] == '{' {
		return at + 1, true
	}
	owner := rawptr(function_end)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	paren := skip_spaces(text, at)
	if paren < len(text) && text[paren] == '(' {
		i := paren + 1
		for {
			n := dot_length(text, i)
			if n == 0 {
				break
			}
			if text[i] == ')' && i + 1 < len(text) && (text[i + 1] == ';' || text[i + 1] == '{') {
				end, ok = i + 2, true
				break
			}
			i += n
		}
		if !ok {
			m.work += i - paren
		}
	}
	if paren > at {
		memo_set(m, owner, text, at, paren, end, ok)
	}
	return ok ? end : at, ok
}

// `[;{]`
@(private = "file")
class_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || (text[at] != ';' && text[at] != '{') {
		return at, false
	}
	return at + 1, true
}

// `^=\w`
@(private = "file")
pod_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '=' || !is_word(text[at + 1]) || !at_line_start(text, at) {
		return at, false
	}
	return at + 2, true
}

// `-\w\b`
@(private = "file")
file_test :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '-' || !is_word(text[at + 1]) || (at + 2 < len(text) && is_word(text[at + 2])) {
		return at, false
	}
	return at + 2, true
}

// A line that is one word (the word of the pattern): `^__DATA__$` and
// `^__END__$`.
@(private = "file")
line_is :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	word := m.pattern.words[0]
	if !has_at(text, at, word) || !at_line_start(text, at) || !at_line_end(text, at + len(word)) {
		return at, false
	}
	return at + len(word), true
}

// `^@@.*`
@(private = "file")
section_line :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "@@") || !at_line_start(text, at) {
		return at, false
	}
	end = at + 2
	for {
		n := dot_length(text, end)
		if n == 0 {
			break
		}
		end += n
	}
	return end, true
}

perl :: proc(shared: ^Common) -> ^Mode {
	PERL_KEYWORDS := keywords({scope = {.Keyword}, words = KEYWORDS[:]}, pattern = {match = words_and_dots, first = set("\\w.")})
	SUBST := mode({scope = {.Subst}, begin = {match = subst_begin, first = set("$@")}, end = lit("}"), keywords = PERL_KEYWORDS})
	METHOD := mode({begin = lit("->{"), end = lit("}")})
	ATTR := mode({scope = {.Attr}, begin = {match = attr, first = set("\\s"), groups = 1}})
	sigil := set("$%@")
	VAR := mode(
		{
			scope = {.Variable},
			variants = variants(
				{begin = {match = var_digit, first = set("$")}},
				{begin = {match = var_named, first = sigil, groups = 3}},
				{begin = {match = var_punctuation, first = sigil}},
			),
			contains = list(ATTR),
		},
	)
	NUMBER := mode(
		{
			scope = {.Number},
			variants = variants(
				{begin = {match = number_fraction, first = set("0.")}},
				{begin = {match = number_decimal, before = .Word, first = set("v\\d"), groups = 2}},
				{begin = {match = number_based, first = set("0"), words = one("o")}},
				{begin = {match = number_based, first = set("0"), words = one("x")}},
				{begin = {match = number_based, first = set("0"), words = one("b")}},
			),
		},
	)
	STRING_CONTAINS := list(shared.BACKSLASH_ESCAPE, SUBST, VAR)
	quote :: proc(open, close: string) -> Mode {
		return {begin = {match = quote_begin, first = set("q"), words = one(open)}, end = lit(close)}
	}
	substitute := set("sty")
	match := set("mq")
	PERL_DEFAULT_CONTAINS := list(
		VAR,
		shared.HASH_COMMENT_MODE,
		COMMENT({match = pod_begin, before = .Line, first = set("=")}, lit("=cut")),
		METHOD,
		mode(
			{
				scope = {.String},
				contains = STRING_CONTAINS,
				variants = variants(
					quote("(", ")"),
					quote("[", "]"),
					quote("{", "}"),
					quote("|", "|"),
					quote("<", ">"),
					{begin = {match = quote_words_q, first = set("q")}, end = lit("q")},
					{begin = lit("'"), end = lit("'"), contains = list(shared.BACKSLASH_ESCAPE)},
					{begin = lit(`"`), end = lit(`"`)},
					{begin = lit("`"), end = lit("`"), contains = list(shared.BACKSLASH_ESCAPE)},
					{begin = {match = braced_word, first = set("{")}},
					{begin = {match = before_fat_comma, first = set("\\-\\w")}},
				),
			},
		),
		NUMBER,
		// regexp container
		mode(
			{
				begin = {match = regexp_container, first = set("!%&*+,\\-/:;<=>?[{(^|~srpg"), groups = 2},
				keywords = keywords({scope = {.Keyword}, words = words("split", "return", "print", "reverse", "grep")}),
				contains = list(
					shared.HASH_COMMENT_MODE,
					mode(
						{
							scope = {.Regexp},
							variants = variants(
								{begin = {match = substitute_delimited, first = substitute, groups = 1}},
								{begin = {match = substitute_paired, first = substitute, words = one("()")}},
								{begin = {match = substitute_paired, first = substitute, words = one("[]")}},
								{begin = {match = substitute_paired, first = substitute, words = one("{}")}},
							),
						},
					),
					mode(
						{
							scope = {.Regexp},
							variants = variants(
								// could be a comment in many languages so do not count
								// as relevant
								{begin = {match = either_words, first = match, words = words("m//", "qr//"), groups = 1}},
								{begin = {match = match_slashes, first = set("mq/")}},
								{begin = {match = match_delimited, first = match, groups = 1}},
								{begin = {match = match_paired, first = match, words = one("()")}},
								{begin = {match = match_paired, first = match, words = one("[]")}},
								{begin = {match = match_paired, first = match, words = one("{}")}},
							),
						},
					),
				),
			},
		),
		mode(
			{
				scope = {.Function},
				begin_keywords = "sub method",
				end = {match = function_end, first = set("\\s(;{"), groups = 1},
				flags = {.Exclude_End},
				contains = list(shared.TITLE_MODE, ATTR),
			},
		),
		mode(
			{
				scope = {.Class},
				begin_keywords = "class",
				end = {match = class_end, first = set(";{")},
				flags = {.Exclude_End},
				contains = list(shared.TITLE_MODE, ATTR, NUMBER),
			},
		),
		mode({begin = {match = file_test, first = set("\\-")}}),
		mode(
			{
				begin = {match = line_is, first = set("_"), words = one("__DATA__")},
				end = {match = line_is, first = set("_"), words = one("__END__")},
				// The upstream names a language that its build does not have,
				// so the text is plain.
				sub_language = "mojolicious",
				contains = list(mode({scope = {.Comment}, begin = {match = section_line, before = .Line, first = set("@")}, end = LINE_END})),
			},
		),
	)
	PERL_DEFAULT_CONTAINS[2].flags += {.Ends_With_Parent}
	SUBST.contains = PERL_DEFAULT_CONTAINS
	METHOD.contains = PERL_DEFAULT_CONTAINS

	return mode({keywords = PERL_KEYWORDS, contains = PERL_DEFAULT_CONTAINS})
}
