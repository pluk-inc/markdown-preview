// The grammar of PHP: a port of `src/languages/php.js` of the upstream.
// It is for code with no `<?php ... ?>` around it; the code of a page
// with such tags in it is `php_template.odin`.
package syntax

@(private = "file")
LITERALS := [?]string {
	"false", "null", "true",
}

@(private = "file")
KWS := [?]string {
	"__CLASS__", "__DIR__", "__FILE__", "__FUNCTION__", "__COMPILER_HALT_OFFSET__", "__LINE__",
	"__METHOD__", "__NAMESPACE__", "__TRAIT__", "die", "echo", "exit", "include", "include_once",
	"print", "require", "require_once", "array", "abstract", "and", "as", "binary", "bool", "boolean",
	"break", "callable", "case", "catch", "class", "clone", "const", "continue", "declare", "default",
	"do", "double", "else", "elseif", "empty", "enddeclare", "endfor", "endforeach", "endif",
	"endswitch", "endwhile", "enum", "eval", "extends", "final", "finally", "float", "for", "foreach",
	"from", "global", "goto", "if", "implements", "instanceof", "insteadof", "int", "integer",
	"interface", "isset", "iterable", "list", "match|0", "mixed", "new", "never", "object", "or",
	"private", "protected", "public", "readonly", "real", "return", "string", "switch", "throw",
	"trait", "try", "unset", "use", "var", "void", "while", "xor", "yield",
}

@(private = "file")
BUILT_INS := [?]string {
	"Error|0", "AppendIterator", "ArgumentCountError", "ArithmeticError", "ArrayIterator",
	"ArrayObject", "AssertionError", "BadFunctionCallException", "BadMethodCallException",
	"CachingIterator", "CallbackFilterIterator", "CompileError", "Countable", "DirectoryIterator",
	"DivisionByZeroError", "DomainException", "EmptyIterator", "ErrorException", "Exception",
	"FilesystemIterator", "FilterIterator", "GlobIterator", "InfiniteIterator",
	"InvalidArgumentException", "IteratorIterator", "LengthException", "LimitIterator",
	"LogicException", "MultipleIterator", "NoRewindIterator", "OutOfBoundsException",
	"OutOfRangeException", "OuterIterator", "OverflowException", "ParentIterator", "ParseError",
	"RangeException", "RecursiveArrayIterator", "RecursiveCachingIterator",
	"RecursiveCallbackFilterIterator", "RecursiveDirectoryIterator", "RecursiveFilterIterator",
	"RecursiveIterator", "RecursiveIteratorIterator", "RecursiveRegexIterator",
	"RecursiveTreeIterator", "RegexIterator", "RuntimeException", "SeekableIterator",
	"SplDoublyLinkedList", "SplFileInfo", "SplFileObject", "SplFixedArray", "SplHeap", "SplMaxHeap",
	"SplMinHeap", "SplObjectStorage", "SplObserver", "SplPriorityQueue", "SplQueue", "SplStack",
	"SplSubject", "SplTempFileObject", "TypeError", "UnderflowException", "UnexpectedValueException",
	"UnhandledMatchError", "ArrayAccess", "BackedEnum", "Closure", "Fiber", "Generator", "Iterator",
	"IteratorAggregate", "Serializable", "Stringable", "Throwable", "Traversable", "UnitEnum",
	"WeakReference", "WeakMap", "Directory", "__PHP_Incomplete_Class", "parent", "php_user_filter",
	"self", "static", "stdClass",
}


// The words of a list with no relevance after them (`normalizeKeywords`),
// in the memory of the grammar.
@(private = "file")
normalize_keywords :: proc(lists: ..[]string) -> []string {
	out := make([dynamic]string)
	for l in lists {
		for word in l {
			name := word
			for i in 0 ..< len(word) {
				if word[i] == '|' {
					name = word[:i]
					break
				}
			}
			append(&out, name)
		}
	}
	return out[:]
}

// The words of a list, each in its other case after it (`dualCase`).
@(private = "file")
dual_case :: proc(items: []string) -> []string {
	out := make([]string, len(items) * 2)
	for item, i in items {
		other := make([]u8, len(item))
		small := true
		for k in 0 ..< len(item) {
			small &&= lower(item[k]) == item[k]
		}
		for k in 0 ..< len(item) {
			b := item[k]
			other[k] = small ? (b >= 'a' && b <= 'z' ? b - 32 : b) : lower(b)
		}
		out[i * 2] = item
		out[i * 2 + 1] = string(other)
	}
	return out
}

// `[a-zA-Z0-9_\x7f-\xff]`: the length of such a character at a place, 0
// for none. The characters U+0080 to U+00FF are two bytes each.
@(private = "file")
name_char_length :: #force_inline proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) {
		return 0
	}
	b := text[at]
	if is_word(b) || b == 0x7f {
		return 1
	}
	return (b == 0xc2 || b == 0xc3) && at + 1 < len(text) ? 2 : 0
}

// `[A-Z]`
@(private = "file")
is_upper :: #force_inline proc "contextless" (b: u8) -> bool {
	return b >= 'A' && b <= 'Z'
}

// `[a-z0-9_\x7f-\xff]`: the length of such a character at a place.
@(private = "file")
small_char_length :: #force_inline proc "contextless" (text: string, at: int) -> int {
	return at < len(text) && is_upper(text[at]) ? 0 : name_char_length(text, at)
}

// `NOT_PERL_ETC`, `(?![A-Za-z0-9])(?![$])`, at a place.
@(private = "file")
not_perl_etc :: #force_inline proc "contextless" (text: string, at: int) -> bool {
	return at >= len(text) || !(is_letter(text[at]) || is_digit(text[at]) || text[at] == '$')
}

// `[a-zA-Z_\x7f-\xff][a-zA-Z0-9_\x7f-\xff]*`: where all the characters
// of a name end; -1 for no name at the place.
@(private = "file")
name_run :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || is_digit(text[at]) {
		return -1
	}
	end := at
	for {
		n := name_char_length(text, end)
		if n == 0 {
			break
		}
		end += n
	}
	return end > at ? end : -1
}

// `IDENT_RE`: a name and `NOT_PERL_ETC`. The longest end: all the
// characters of the name, or, with "$" after them, fewer (`ident_shorter`).
// -1 for none.
@(private = "file")
ident_end :: proc "contextless" (text: string, at: int) -> int {
	run := name_run(text, at)
	if run < 0 || run >= len(text) || text[run] != '$' {
		return run
	}
	return ident_shorter(text, at, run)
}

// The next end of `IDENT_RE` before the end `end`, which the expression
// tries when what is after `IDENT_RE` does not match: a place in the
// name before a character that is no letter and no digit ("_", or one of
// `\x7f-\xff`). -1 for none.
@(private = "file")
ident_shorter :: proc "contextless" (text: string, at: int, end: int) -> int {
	p := end
	for {
		p -= text[p - 1] & 0xc0 == 0x80 ? 2 : 1
		if p <= at {
			return -1
		}
		if !(is_letter(text[p]) || is_digit(text[p])) {
			return p
		}
	}
}

// `PASCAL_CASE_CLASS_NAME_RE`:
// `(\\?[A-Z][a-z0-9_\x7f-\xff]+|\\?[A-Z]+(?=[A-Z][a-z0-9_\x7f-\xff])){1,}`
// and `NOT_PERL_ETC`. Will not detect camelCase classes.
//
// At a place one of the two choices fits at most: one capital and small
// characters (all of them, or fewer when the name ends there), or, of
// two capitals or more before a small character, all but the last. So
// the turns are one chain, and the expression gives the last place of
// the chain after a small character where `NOT_PERL_ETC` holds: `best`
// (-1 for none). `whole` is the end of the chain when its last turn is of
// the first choice (-1 when not): the one end with something that is no
// character of a name after it.
@(private = "file")
pascal_ends :: proc "contextless" (text: string, at: int) -> (whole: int, best: int, read: int) {
	whole, best = -1, -1
	p := at
	for {
		first := p
		if first < len(text) && text[first] == '\\' {
			first += 1
		}
		if first >= len(text) || !is_upper(text[first]) {
			break
		}
		capitals := first + 1
		for capitals < len(text) && is_upper(text[capitals]) {
			capitals += 1
		}
		p = capitals
		n := small_char_length(text, capitals)
		if n == 0 {
			break
		}
		if capitals - first >= 2 {
			// `\\?[A-Z]+(?=[A-Z][a-z0-9_\x7f-\xff])`
			p = capitals - 1
			whole = -1
			continue
		}
		for n > 0 {
			p += n
			if not_perl_etc(text, p) {
				best = p
			}
			n = small_char_length(text, p)
		}
		whole = p
	}
	return whole, best, p - at
}

// `UPCASE_NAME_RE`: `[A-Z]+` and `NOT_PERL_ETC`; -1 for none.
@(private = "file")
upcase_end :: proc "contextless" (text: string, at: int) -> int {
	end := at
	for end < len(text) && is_upper(text[end]) {
		end += 1
	}
	return end > at && not_perl_etc(text, end) ? end : -1
}

// `\$+` and `IDENT_RE`
@(private = "file")
variable :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] != '$' {
		return at, false
	}
	name := at + 1
	for name < len(text) && text[name] == '$' {
		name += 1
	}
	end = ident_end(text, name)
	if end < 0 {
		m.work += name - at
		return at, false
	}
	return end, true
}

// `\$this\b`
@(private = "file")
this_variable :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if has_at(text, at, "$this") && word_boundary(text, at + 5) {
		return at + 5, true
	}
	return at, false
}

// `\$\w+`
@(private = "file")
subst_variable :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '$' || !is_word(text[at + 1]) {
		return at, false
	}
	end = word_end(text, at + 2)
	return end, true
}

// `<<<[ \t]*(?:(\w+)|"(\w+)")\n`, and with the quote "'" as the word of
// the pattern `<<<[ \t]*'(\w+)'\n`.
@(private = "file")
heredoc_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "<<<") {
		return at, false
	}
	nowdoc := m.pattern.words != nil
	name := at + 3
	for name < len(text) && (text[name] == ' ' || text[name] == '\t') {
		name += 1
	}
	quote: u8
	if name < len(text) && text[name] == (nowdoc ? '\'' : '"') {
		quote = text[name]
		name += 1
	} else if nowdoc {
		return at, false
	}
	end = word_end(text, name)
	if end == name {
		return at, false
	}
	m.groups[1], m.groups[2] = {-1, -1}, {-1, -1}
	m.groups[quote == '"' ? 2 : 1] = {name, end}
	if quote != 0 {
		if end >= len(text) || text[end] != quote {
			return at, false
		}
		end += 1
	}
	if end >= len(text) || text[end] != '\n' {
		return at, false
	}
	return end + 1, true
}

// `[ \t]*(\w+)\b`: the end of a text of lines. An answer of "none" is
// the same at each space of a run of spaces, and it is kept for the run.
@(private = "file")
heredoc_end :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	spaces := text[at] == ' ' || text[at] == '\t'
	owner := rawptr(heredoc_end)
	if spaces {
		if _, _, known := memo_get(m, owner, text, at); known {
			return at, false
		}
	}
	name := at
	for name < len(text) && (text[name] == ' ' || text[name] == '\t') {
		name += 1
	}
	end = word_end(text, name)
	if end == name {
		if spaces {
			memo_set(m, owner, text, at, name, at, false)
		}
		return at, false
	}
	m.groups[1] = {name, end}
	return end, true
}

// `\b0[bB][01]+(?:_[01]+)*\b`, `\b0[oO][0-7]+(?:_[0-7]+)*\b` and
// `\b0[xX][\da-fA-F]+(?:_[\da-fA-F]+)*\b`: the small letter of the base
// is the word of the pattern. The digits are all that there are, as a
// word character is after each shorter end.
@(private = "file")
number_based :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	letter := m.pattern.words[0][0]
	if at + 2 >= len(text) || text[at] != '0' || lower(text[at + 1]) != letter || !word_boundary(text, at) {
		return at, false
	}
	// `D+(?:_D+)*` is `D(_?D)*`.
	kind := digits_of_letter(letter)
	if !is_digit_of(text[at + 2], kind) {
		return at, false
	}
	end = more_digits_end(text, at + 3, kind)
	if end < len(text) && is_word(text[end]) {
		return at, false
	}
	return end, true
}

// `\d+(?:_\d+)*` from a place: where it ends (the place for none).
@(private = "file")
decimal_digits :: proc "contextless" (text: string, at: int) -> int {
	if at >= len(text) || !is_digit(text[at]) {
		return at
	}
	return more_digits_end(text, at + 1, .Decimal)
}

// `(?:\b\d+(?:_\d+)*(\.(?:\d+(?:_\d+)*))?|\B\.\d+)(?:[eE][+-]?\d+)?`
// Decimals w/ underscore support, with optional fragments and scientific
// exponent (e) suffix.
@(private = "file")
number_decimal :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) {
		return at, false
	}
	if is_digit(text[at]) {
		if !word_boundary(text, at) {
			return at, false
		}
		end = decimal_digits(text, at)
		if end < len(text) && text[end] == '.' {
			if fraction := decimal_digits(text, end + 1); fraction > end + 1 {
				end = fraction
			}
		}
	} else if text[at] == '.' && at + 1 < len(text) && is_digit(text[at + 1]) && !(at > 0 && is_word(text[at - 1])) {
		end = at + 2
		for end < len(text) && is_digit(text[end]) {
			end += 1
		}
	} else {
		return at, false
	}
	if end < len(text) && (text[end] == 'e' || text[end] == 'E') {
		exponent := end + 1
		if exponent < len(text) && (text[exponent] == '+' || text[exponent] == '-') {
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

// `[ \t\n]*` from a place (`WHITESPACE`: the list of valid whitespaces,
// because a non-breaking space might be part of a name).
@(private = "file")
skip_whitespace :: #force_inline proc "contextless" (text: string, at: int) -> int {
	end := at
	for end < len(text) && (text[end] == ' ' || text[end] == '\t' || text[end] == '\n') {
		end += 1
	}
	return end
}

// The list `[/new/, WHITESPACE+, (?! a built-in \b), PASCAL_CASE_CLASS_NAME_RE]`.
// The look ahead is to prevent built ins from being confused as the
// class constructor call; the index of the pattern has their words.
@(private = "file")
constructor_call :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "new") {
		return at, false
	}
	name := skip_whitespace(text, at + 3)
	if name == at + 3 || indexed_word_end(text, name, m.pattern.index, .None, true) >= 0 {
		return at, false
	}
	_, best, read := pascal_ends(text, name)
	if best < 0 {
		m.work += read
		return at, false
	}
	m.groups[1] = {at, at + 3}
	m.groups[2] = {at + 3, name}
	m.groups[3] = {name, name}
	m.groups[4] = {name, best}
	return best, true
}

// `CONSTANT_REFERENCE`: `IDENT_RE` and `\b(?!\()`. Where it ends; -1
// for none.
@(private = "file")
constant_reference_end :: proc "contextless" (text: string, at: int) -> int {
	for end := ident_end(text, at); end >= 0; end = ident_shorter(text, at, end) {
		if word_boundary(text, end) && !(end < len(text) && text[end] == '(') {
			return end
		}
	}
	return -1
}

// `::(?!class\b)`: where it ends; -1 for none.
@(private = "file")
colons_not_class :: #force_inline proc "contextless" (text: string, at: int) -> int {
	if !has_at(text, at, "::") || (has_at(text, at + 2, "class") && word_boundary(text, at + 7)) {
		return -1
	}
	return at + 2
}

// The list `[/::(?!class\b)/, CONSTANT_REFERENCE]`
@(private = "file")
colon_constant :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	name := colons_not_class(text, at)
	if name < 0 {
		return at, false
	}
	end = constant_reference_end(text, name)
	if end < 0 {
		return at, false
	}
	m.groups[1] = {at, name}
	m.groups[2] = {name, end}
	return end, true
}

// The list `[/::/, /class/]`
@(private = "file")
colon_class :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "::class") {
		return at, false
	}
	m.groups[1] = {at, at + 2}
	m.groups[2] = {at + 2, at + 7}
	return at + 7, true
}

// The lists that start with `PASCAL_CASE_CLASS_NAME_RE` and have "::"
// after it; the word of the pattern says which:
// "constant": `[PASCAL_CASE_CLASS_NAME_RE, /::(?!class\b)/, CONSTANT_REFERENCE]`
// "colons": `[PASCAL_CASE_CLASS_NAME_RE, /::(?!class\b)/]`
// "class": `[PASCAL_CASE_CLASS_NAME_RE, /::/, /class/]`
// The name of the class is the one end of the expression that can have
// a colon after it. The three are tried at the same places one after
// the other, so the end of the name is kept for a place.
@(private = "file")
class_colon :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	owner := rawptr(class_colon)
	name, _, known := memo_get(m, owner, text, at)
	if !known {
		read: int
		name, _, read = pascal_ends(text, at)
		if name < 0 || !has_at(text, name, "::") {
			m.work += read
			name = -1
		}
		memo_set(m, owner, text, at, at + 1, name, name >= 0)
	}
	if name < 0 {
		return at, false
	}
	m.groups[1] = {at, name}
	switch m.pattern.words[0] {
	case "constant":
		after := colons_not_class(text, name)
		if after < 0 {
			return at, false
		}
		end = constant_reference_end(text, after)
		if end < 0 {
			return at, false
		}
		m.groups[2] = {name, after}
		m.groups[3] = {after, end}
		return end, true
	case "colons":
		end = colons_not_class(text, name)
		if end < 0 {
			return at, false
		}
		m.groups[2] = {name, end}
		return end, true
	case:
		if !has_at(text, name, "::class") {
			return at, false
		}
		m.groups[2] = {name, name + 2}
		m.groups[3] = {name + 2, name + 7}
		return name + 7, true
	}
}

// `IDENT_RE(?=:)(?!::)`: the name of an argument. With a colon after
// it the name is all its characters, so the answer is the same at each
// character of a name that is no digit, and it is kept for the name.
@(private = "file")
named_argument :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || is_digit(text[at]) || name_char_length(text, at) == 0 {
		return at, false
	}
	owner := rawptr(named_argument)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	end = name_run(text, at)
	ok = end < len(text) && text[end] == ':' && !(end + 1 < len(text) && text[end + 1] == ':')
	memo_set(m, owner, text, at, end, end, ok)
	return ok ? end : at, ok
}

// The list
// `[/\b/, (?!fn\b|function\b| a keyword \b ... |yield| a built-in \b), IDENT_RE, WHITESPACE*, /(?=\()/]`
// The look ahead is to prevent keywords from being confused as the
// function title; the index of the pattern has the words. The last
// keyword of the upstream ("yield") has no `\b` after it, so each name
// that starts with it is left out. With a parenthesis after it the name
// is all its characters.
@(private = "file")
function_invoke :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !word_boundary(text, at) {
		return at, false
	}
	name := name_run(text, at)
	if name < 0 || has_at(text, at, "yield") || indexed_word_end(text, at, m.pattern.index, .None, true) >= 0 {
		return at, false
	}
	end = skip_whitespace(text, name)
	if end >= len(text) || text[end] != '(' {
		m.work += end - at
		return at, false
	}
	m.groups[1] = {at, at}
	m.groups[2] = {at, at}
	m.groups[3] = {at, name}
	m.groups[4] = {name, end}
	m.groups[5] = {end, end}
	return end, true
}

// `#\[\s*\\?` and then `PASCAL_CASE_CLASS_NAME_RE` or `UPCASE_NAME_RE`
@(private = "file")
attribute_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "#[") {
		return at, false
	}
	name := skip_spaces(text, at + 2)
	if name < len(text) && text[name] == '\\' {
		name += 1
	}
	if _, best, _ := pascal_ends(text, name); best >= 0 {
		return best, true
	}
	if end = upcase_end(text, name); end >= 0 {
		return end, true
	}
	m.work += name - at
	return at, false
}

// `PASCAL_CASE_CLASS_NAME_RE` alone.
@(private = "file")
pascal_case_class_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	_, best, read := pascal_ends(text, at)
	if best < 0 {
		m.work += read
		return at, false
	}
	return best, true
}

// `UPCASE_NAME_RE` alone.
@(private = "file")
upcase_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = upcase_end(text, at)
	return end >= 0 ? end : at, end >= 0
}

// The list `[/const/, /\s/, IDENT_RE]`
@(private = "file")
const_name :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "const") {
		return at, false
	}
	space := space_length(text, at + 5)
	if space == 0 {
		return at, false
	}
	end = ident_end(text, at + 5 + space)
	if end < 0 {
		return at, false
	}
	m.groups[1] = {at, at + 5}
	m.groups[2] = {at + 5, at + 5 + space}
	m.groups[3] = {at + 5 + space, end}
	return end, true
}

// A set of first bytes and some bytes more.
@(private = "file")
with_bytes :: proc(first: First, bytes: ..u8) -> First {
	out := first
	for b in bytes {
		out.bytes[b >> 6] |= 1 << uint(b & 63)
	}
	return out
}

php :: proc(shared: ^Common) -> ^Mode {
	// The first bytes of a name: a letter, "_", and `\x7f-\xff`.
	NAME := with_bytes(set("a-zA-Z_"), 0x7f, 0xc2, 0xc3)
	PASCAL := set("A-Z\\\\")

	VARIABLE := mode({scope = {.Variable}, begin = {match = variable, first = set("$")}})
	PREPROCESSOR := mode(
		{
			scope = {.Meta},
			variants = variants(
				{begin = lit("<?php")},
				{begin = lit("<?=")},
				// less relevant per PSR-1 which says not to use short-tags
				{begin = lit("<?")},
				{begin = lit("?>")}, // end php tag
			),
		},
	)
	SUBST := mode(
		{scope = {.Subst}, variants = variants({begin = {match = subst_variable, first = set("$")}}, {begin = lit("{$"), end = lit("}")})},
	)
	// The `APOS_STRING_MODE` and the `QUOTE_STRING_MODE` of the shared
	// modes with no `illegal`: a string can go on to the next lines.
	SINGLE_QUOTED := Mode{scope = {.String}, begin = lit("'"), end = lit("'"), contains = list(shared.BACKSLASH_ESCAPE)}
	DOUBLE_QUOTED := Mode{scope = {.String}, begin = lit(`"`), end = lit(`"`), contains = list(shared.BACKSLASH_ESCAPE, SUBST)}

	HEREDOC := Mode {
		begin = {match = heredoc_begin, first = set("<"), groups = 2},
		end = {match = heredoc_end, first = set(" \t\\w"), groups = 1},
		contains = list(shared.BACKSLASH_ESCAPE, SUBST),
		on_begin = proc(text: string, index, end: int, m: ^Match, data: ^Mode_Data) -> (ignore: bool) {
			name := m.groups[1][0] >= 0 ? m.groups[1] : m.groups[2]
			data.begin_match = text[name[0]:name[1]]
			return false
		},
		on_end = proc(text: string, index, end: int, m: ^Match, data: ^Mode_Data) -> (ignore: bool) {
			return data.begin_match != text[m.groups[1][0]:m.groups[1][1]]
		},
	}

	NOWDOC := Mode {
		begin = {match = heredoc_begin, first = set("<"), words = one("'"), groups = 1},
		end = {match = heredoc_end, first = set(" \t\\w"), groups = 1},
	}
	END_SAME_AS_BEGIN(&NOWDOC)
	STRING := mode({scope = {.String}, variants = variants(DOUBLE_QUOTED, SINGLE_QUOTED, HEREDOC, NOWDOC)})
	NUMBER := mode(
		{
			scope = {.Number},
			variants = variants(
				{begin = {match = number_based, first = set("0"), words = one("b")}}, // Binary w/ underscore support
				{begin = {match = number_based, first = set("0"), words = one("o")}}, // Octals w/ underscore support
				{begin = {match = number_based, first = set("0"), words = one("x")}}, // Hex w/ underscore support
				{begin = {match = number_decimal, first = set("\\d."), groups = 1}},
			),
		},
	)

	KEYWORDS := keywords(
		{scope = {.Keyword}, words = KWS[:]},
		{scope = {.Literal}, words = dual_case(LITERALS[:])},
		{scope = {.Built_In}, words = BUILT_INS[:]},
	)

	CONSTRUCTOR_CALL := mode(
		{
			variants = variants(
				{
					begin = {match = constructor_call, first = set("n"), index = word_index(normalize_keywords(BUILT_INS[:])), groups = 4},
					begin_scopes = scopes({.Keyword}, {}, {}, {.Title, .Class_}),
				},
			),
		},
	)

	LEFT_AND_RIGHT_SIDE_OF_DOUBLE_COLON := mode(
		{
			variants = variants(
				{begin = {match = colon_constant, first = set(":"), groups = 2}, begin_scopes = scopes({}, {.Variable, .Constant_})},
				{begin = {match = colon_class, first = set(":"), groups = 2}, begin_scopes = scopes({}, {.Variable, .Language_})},
				{
					begin = {match = class_colon, first = PASCAL, words = one("constant"), groups = 3},
					begin_scopes = scopes({.Title, .Class_}, {}, {.Variable, .Constant_}),
				},
				{begin = {match = class_colon, first = PASCAL, words = one("colons"), groups = 2}, begin_scopes = scopes({.Title, .Class_}, {})},
				{
					begin = {match = class_colon, first = PASCAL, words = one("class"), groups = 3},
					begin_scopes = scopes({.Title, .Class_}, {}, {.Variable, .Language_}),
				},
			),
		},
	)

	NAMED_ARGUMENT := mode({scope = {.Attr}, begin = {match = named_argument, first = NAME}})
	PARAMS_MODE := mode({begin = lit("("), end = lit(")"), keywords = KEYWORDS})
	FUNCTION_INVOKE := mode(
		{
			begin = {
				match = function_invoke, before = .Word,
				first = NAME,
				index = word_index(normalize_keywords(words("fn", "function"), KWS[:], BUILT_INS[:])),
				groups = 5,
			},
			begin_scopes = scopes({}, {}, {.Title, .Function_, .Invoke__}, {}, {}),
			contains = list(PARAMS_MODE),
		},
	)
	PARAMS_MODE.contains = list(
		NAMED_ARGUMENT,
		VARIABLE,
		LEFT_AND_RIGHT_SIDE_OF_DOUBLE_COLON,
		shared.C_BLOCK_COMMENT_MODE,
		shared.C_LINE_COMMENT_MODE,
		shared.HASH_COMMENT_MODE,
		STRING,
		NUMBER,
		CONSTRUCTOR_CALL,
		FUNCTION_INVOKE,
	)

	ATTRIBUTE_CONTAINS := list(
		NAMED_ARGUMENT,
		LEFT_AND_RIGHT_SIDE_OF_DOUBLE_COLON,
		shared.C_BLOCK_COMMENT_MODE,
		shared.C_LINE_COMMENT_MODE,
		shared.HASH_COMMENT_MODE,
		STRING,
		NUMBER,
		CONSTRUCTOR_CALL,
	)

	ATTRIBUTE_KEYWORDS := keywords({scope = {.Literal}, words = LITERALS[:]}, {scope = {.Keyword}, words = words("new", "array")})
	ATTRIBUTES := mode(
		{
			begin = {match = attribute_begin, first = set("#")},
			begin_scope = {.Meta},
			end = lit("]"),
			end_scope = {.Meta},
			keywords = ATTRIBUTE_KEYWORDS,
			contains = concat(
				list(mode({begin = lit("["), end = lit("]"), keywords = ATTRIBUTE_KEYWORDS, contains = concat(list(SELF), ATTRIBUTE_CONTAINS)})),
				ATTRIBUTE_CONTAINS,
				list(
					mode(
						{
							scope = {.Meta},
							variants = variants(
								{begin = {match = pascal_case_class_name, first = PASCAL, groups = 1}},
								{begin = {match = upcase_name, first = set("A-Z")}},
							),
						},
					),
				),
			),
		},
	)

	return mode(
		{
			keywords = KEYWORDS,
			contains = list(
				ATTRIBUTES,
				shared.HASH_COMMENT_MODE,
				COMMENT(lit("//"), LINE_END),
				COMMENT(lit("/*"), lit("*/"), mode({scope = {.Doctag}, begin = {match = at_letters, first = set("@")}})),
				mode(
					{
						begin = lit("__halt_compiler();"),
						keywords = keywords({scope = {.Keyword}, words = words("__halt_compiler")}),
						starts = mode(
							{
								scope = {.Comment},
								end = MATCH_NOTHING,
								contains = list(mode({begin = lit("?>"), scope = {.Meta}, flags = {.Ends_Parent}})),
							},
						),
					},
				),
				PREPROCESSOR,
				mode({scope = {.Variable, .Language_}, begin = {match = this_variable, first = set("$")}}),
				VARIABLE,
				FUNCTION_INVOKE,
				LEFT_AND_RIGHT_SIDE_OF_DOUBLE_COLON,
				mode({begin = {match = const_name, first = set("c"), groups = 3}, begin_scopes = scopes({.Keyword}, {}, {.Variable, .Constant_})}),
				CONSTRUCTOR_CALL,
				mode(
					{
						scope = {.Function},
						begin_keywords = "fn function",
						end = one_of(";{"),
						flags = {.Exclude_End},
						illegal = one_of("$%["),
						contains = list(
							mode({begin_keywords = "use"}),
							shared.UNDERSCORE_TITLE_MODE,
							mode(
								{
									begin = lit("=>"), // No markup, just a relevance booster
									flags = {.Ends_Parent},
								},
							),
							mode(
								{
									scope = {.Params},
									begin = lit("("),
									end = lit(")"),
									flags = {.Exclude_Begin, .Exclude_End},
									keywords = KEYWORDS,
									contains = list(
										SELF,
										ATTRIBUTES,
										VARIABLE,
										LEFT_AND_RIGHT_SIDE_OF_DOUBLE_COLON,
										shared.C_BLOCK_COMMENT_MODE,
										shared.C_LINE_COMMENT_MODE,
										shared.HASH_COMMENT_MODE,
										STRING,
										NUMBER,
									),
								},
							),
						),
					},
				),
				mode(
					{
						scope = {.Class},
						variants = variants(
							{begin_keywords = "enum", illegal = one_of(`($"`)},
							{begin_keywords = "class interface trait", illegal = one_of(`:($"`)},
						),
						end = lit("{"),
						flags = {.Exclude_End},
						contains = list(mode({begin_keywords = "extends implements"}), shared.UNDERSCORE_TITLE_MODE),
					},
				),
				// both use and namespace still use "old style" rules (vs
				// multi-match) because the namespace name can include `\` and
				// we still want each element to be treated as its own
				// *individual* title
				mode(
					{
						begin_keywords = "namespace",
						end = lit(";"),
						illegal = one_of(".'"),
						contains = list(mode(inherit(shared.UNDERSCORE_TITLE_MODE^, {scope = {.Title, .Class_}}))),
					},
				),
				mode(
					{
						begin_keywords = "use",
						end = lit(";"),
						contains = list(
							// TODO: title.function vs title.class
							mode({scope = {.Keyword}, begin = bounded(words("as", "const", "function"))}),
							// TODO: could be title.class or title.function
							shared.UNDERSCORE_TITLE_MODE,
						),
					},
				),
				STRING,
				NUMBER,
			),
		},
	)
}
