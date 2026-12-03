// The modes of a grammar and the compile step: a port of the mode
// compiler of the upstream (`src/lib/mode_compiler.js`, with
// `compiler_extensions.js`, `compile_keywords.js` and `ext/multi_class.js`).
//
// A grammar is a graph of modes, which a procedure of its language builds
// (`json` in `json.odin`) as the upstream builds it, with the same names.
// The compile step then changes the modes in place, as the upstream does:
// it puts the variants of a mode in the place of the mode, gives a mode
// that depends on its parent a copy for each parent, makes the pattern of
// `begin_keywords`, compiles the keywords, and gives each mode the list
// of the patterns that the engine looks for while the mode is the top one
// (`Mode.rules`: the `begin` of each mode that it contains, its end, and
// its `illegal`), with the table of first bytes that makes the search
// fast.
//
// A grammar with no case (`case_insensitive`) says so in its first mode,
// and so does one whose expressions have the flag for Unicode classes
// (`unicodeRegex`); the compile step tells each pattern how it reads
// letters (`Pattern.fold`), and the matchers that more than one language
// uses read that. The matchers of the grammar itself are written for its
// flags.
//
// What of the upstream is not here, because no grammar of the build uses
// it: `beforeMatch`, compiler extensions of a language, a grammar that
// gives its tokens itself (`__emitTokens`), and a mode that names more
// than one language for the text in it (`subLanguage` as a list), which
// chooses among them. The names of scopes of a language
// (`classNameAliases`) are not a table here: a grammar writes the scope
// that the name stands for, and says so beside it. Relevance is not here
// at all: it chooses a language for a text that names none, and the app
// names the language. The upstream gives each use of one of its
// shared modes (`modes.odin`) a copy; here they are shared, which is the
// same, as a mode that depends on its parent has a copy for each parent
// in both.
package syntax

import "base:intrinsics"
import "core:slice"
import "core:strings"

Flag :: enum u8 {
	Return_Begin,
	Exclude_Begin,
	Return_End,
	Exclude_End,
	Ends_With_Parent,
	Ends_Parent,
	Skip,
}

Flags :: bit_set[Flag;u8]

// What a callback of a mode keeps from the start of the mode to its end
// (`data` of a mode in the upstream). One for each mode and each text.
Mode_Data :: struct {
	// Of a mode whose end is the same word as its start
	// (`END_SAME_AS_BEGIN`): the first group of the start.
	begin_match: string,
}

// `on:begin` and `on:end` of a mode: called for a match of the start or
// of the end of the mode, at bytes `index` to `end` of `text`, with the
// groups in `m`. It gives true to say that the match is not one
// (`ignoreMatch`).
Callback :: #type proc(text: string, index, end: int, m: ^Match, data: ^Mode_Data) -> (ignore: bool)

// The words of a mode that have a scope of their own.
Keywords :: struct {
	// `$pattern`: what a word is. Not given: `\w+`.
	pattern:     Pattern,
	lists:       []Keyword_List,
	// The compile step makes these.
	is_compiled: bool,
	table:       map[string]Scope,
}

// The words of one scope. A word can have "|" and a number after it (its
// relevance in the upstream), which is not part of the word. Words of no
// scope (a name of a scope that starts with "_" in the upstream) are only
// for relevance: they have no span.
Keyword_List :: struct {
	scope: Scope,
	words: []string,
}

// The kind of a pattern that the engine looks for in a mode.
Rule_Kind :: enum u8 {
	Begin, // the start of a mode that the mode contains
	End, // the end of the mode, or of a parent that it ends with
	Illegal,
}

Mode_Rule :: struct {
	kind: Rule_Kind,
	mode: ^Mode, // of `Begin`
}

// A mode. The fields before `is_compiled` are what a grammar writes,
// with the names of the upstream; `match` of the upstream is `begin`, and
// `className` is `scope`.
Mode :: struct {
	scope:           Scope,
	begin:           Pattern,
	end:             Pattern,
	illegal:         Pattern,
	// `beginScope` and `endScope` that name one scope: the whole match is
	// in it.
	begin_scope:     Scope,
	end_scope:       Scope,
	// `beginScope` and `endScope` (and `scope` beside a `match` that is a
	// list) that name a scope for the pieces of a pattern that is a list:
	// the scope of piece 1 is first. A piece with no scope is text of the
	// mode, with its keywords.
	begin_scopes:    []Scope,
	end_scopes:      []Scope,
	// The words that start the mode, with a space between two.
	begin_keywords:  string,
	keywords:        ^Keywords,
	// The modes that can start inside this one. `SELF` is the mode itself.
	contains:        []^Mode,
	// The mode stands for these: each is the mode with the fields that
	// the variant gives in the place of its own.
	variants:        []Mode,
	// The mode that starts where this one ends.
	starts:          ^Mode,
	flags:           Flags,
	on_begin:        Callback,
	on_end:          Callback,
	// `subLanguage`: the text of the mode is text of this language.
	sub_language:    string,
	// Of the first mode of a grammar: `case_insensitive` and
	// `unicodeRegex`.
	case_insensitive: bool,
	unicode_regex:   bool,

	// The compile step makes the rest.
	is_compiled:     bool,
	// The number of the mode in its language, for its data.
	id:              int,
	// The grammar of `sub_language`; nil when the package has none.
	sub_grammar:     ^Grammar,
	// A callback of the compile step that runs before `on_begin`.
	before_begin:    Callback,
	cached_variants: []^Mode,
	// The patterns that end the mode: its own `end`, and after it those
	// of the parent when the mode ends with its parent. The first in this
	// order that matches at a place is the match.
	terminator_end:  []^Pattern,
	keyword_pattern: Pattern,
	// What the engine looks for while this mode is the top one, in the
	// order in which the patterns are tried at a place.
	rules:           []Mode_Rule,
	// The number of `Begin` rules.
	count:           int,
	// For each byte, the rules that can match at a place with that byte,
	// as bits (bit `i` is rule `i`); entry 256 is the end of the text.
	// Memory of its own, which the compile step makes: a mode is copied
	// some times while its grammar is built, and it is small without it.
	table:           ^[257]u64,
	// The rules that match only at the start of a line, and those that
	// do not match between two word characters (`Before`).
	line_rules:      u64,
	word_rules:      u64,
	// For a mode with a rule that knows its second byte (`Second`): the
	// rules that can match at a place by its first byte alone, and those
	// that can by its second byte. A rule that knows nothing is in all
	// of `sure`.
	second:          ^Second_Table,
}

Second_Table :: struct {
	sure:  [256]u64,
	bytes: [256]u64,
}

// A grammar that is compiled.
Language :: struct {
	root:  ^Mode,
	// The number of modes, for the data of each (`Mode.id`).
	modes: int,
	// How its patterns read letters.
	fold:  Fold,
}

// `'self'` in `contains`: the mode that has the list.
SELF_MODE: Mode
SELF := &SELF_MODE

// A new mode of a grammar, in the memory of the grammar (`context.allocator`
// while a grammar is built).
mode :: proc(m: Mode) -> ^Mode {
	return new_clone(m)
}

// The keywords of a mode, in the memory of the grammar: the words of
// each scope, and `$pattern` when a word is not `\w+`.
keywords :: proc(lists: ..Keyword_List, pattern := Pattern{}) -> ^Keywords {
	out := new(Keywords)
	out.pattern = pattern
	out.lists = slice.clone(lists)
	return out
}

// A list of variants, and a list of scopes for the pieces of a pattern,
// in the memory of the grammar.
variants :: proc(modes: ..Mode) -> []Mode {
	return slice.clone(modes)
}

scopes :: proc(of_pieces: ..Scope) -> []Scope {
	return slice.clone(of_pieces)
}

// A list of modes for `contains`, in the memory of the grammar.
list :: proc(modes: ..^Mode) -> []^Mode {
	return slice.clone(modes)
}

// Some lists of modes as one (`[...A, ...B]`).
concat :: proc(lists: ..[]^Mode) -> []^Mode {
	n := 0
	for l in lists {
		n += len(l)
	}
	out := make([dynamic]^Mode, 0, n)
	for l in lists {
		append(&out, ..l)
	}
	return out[:]
}

// A mode with the fields of `over` that are given in the place of its
// own (`inherit(original, over)` of the upstream, for the fields that a
// grammar writes). A field that is zero in `over` is "not given".
inherit :: proc(original: Mode, over: Mode) -> Mode {
	out := original
	if over.scope != {} {out.scope = over.scope}
	if over.begin.match != nil {out.begin = over.begin}
	if over.end.match != nil {out.end = over.end}
	if over.illegal.match != nil {out.illegal = over.illegal}
	if over.begin_scope != {} {out.begin_scope = over.begin_scope}
	if over.end_scope != {} {out.end_scope = over.end_scope}
	if over.begin_scopes != nil {out.begin_scopes = over.begin_scopes}
	if over.end_scopes != nil {out.end_scopes = over.end_scopes}
	if over.begin_keywords != "" {out.begin_keywords = over.begin_keywords}
	if over.keywords != nil {out.keywords = over.keywords}
	if over.contains != nil {out.contains = over.contains}
	if over.variants != nil {out.variants = over.variants}
	if over.starts != nil {out.starts = over.starts}
	if over.flags != {} {out.flags += over.flags}
	if over.on_begin != nil {out.on_begin = over.on_begin}
	if over.on_end != nil {out.on_end = over.on_end}
	if over.sub_language != "" {out.sub_language = over.sub_language}
	return out
}

// Compiles a grammar (`compileLanguage`). The memory of the result is
// `context.allocator`.
compile_language :: proc(root: ^Mode) -> ^Language {
	language := new(Language)
	language.root = root
	if root.case_insensitive {
		language.fold = root.unicode_regex ? .Unicode : .ASCII
	}
	compile_mode(language, root, nil)
	return language
}

// Skips a match with a dot before it (`skipIfHasPrecedingDot`): a word
// of `begin_keywords` after a dot is the name of a member, not the word.
skip_if_has_preceding_dot :: proc(text: string, index, end: int, m: ^Match, data: ^Mode_Data) -> (ignore: bool) {
	return index > 0 && text[index - 1] == '.'
}

// The pattern of `begin_keywords`:
// `\b(` the words with `|` between `)(?!\.)(?=\b|\s)`.
// When the text after a word does not fit, the next word is tried, as
// the expression does.
begin_keywords_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	fold := m.pattern.fold
	if !word_boundary_fold(text, at, fold) {
		return at, false
	}
	for word in m.pattern.words {
		end = word_end_at(text, at, word, fold)
		if end < 0 {
			continue
		}
		if end < len(text) && text[end] == '.' {
			continue
		}
		if word_boundary_fold(text, end, fold) || space_length(text, end) > 0 {
			m.groups[1] = {at, end}
			return end, true
		}
	}
	return at, false
}

// The words of keywords as a table (`compileKeywords`). A word that is
// in two lists has the scope of the later list. In a language with no
// case the table has the words in small letters.
compile_keywords :: proc(keywords: ^Keywords, fold: Fold) {
	if keywords.is_compiled {
		return
	}
	keywords.is_compiled = true
	keywords.table = make(map[string]Scope)
	for l in keywords.lists {
		for word in l.words {
			name := word
			if bar := strings.index_byte(word, '|'); bar >= 0 {
				name = word[:bar]
			}
			if fold != .None {
				name = strings.to_lower(name)
			}
			keywords.table[name] = l.scope
		}
	}
}

// Whether a mode depends on its parent (`dependencyOnParent`): then each
// parent needs a copy of it.
@(private = "file")
dependency_on_parent :: proc(m: ^Mode) -> bool {
	if m == nil {
		return false
	}
	return .Ends_With_Parent in m.flags || dependency_on_parent(m.starts)
}

// The modes that stand in the place of a mode in a list
// (`expandOrCloneMode`): its variants, or a copy of it when it depends on
// its parent, or the mode itself.
@(private = "file")
expand_or_clone_mode :: proc(m: ^Mode, out: ^[dynamic]^Mode) {
	if len(m.variants) > 0 && m.cached_variants == nil {
		// The mode has its list only after each variant is made, as in the
		// upstream: a variant is a copy of the mode with no list of its
		// own, so `SELF` in a variant is that variant alone.
		made_variants := make([]^Mode, len(m.variants))
		for variant, i in m.variants {
			made := new_clone(inherit(m^, variant))
			made.variants = nil
			made_variants[i] = made
		}
		m.cached_variants = made_variants
	}
	if m.cached_variants != nil {
		append(out, ..m.cached_variants)
		return
	}
	if dependency_on_parent(m) {
		copied := new_clone(m^)
		if m.starts != nil {
			copied.starts = new_clone(m.starts^)
		}
		append(out, copied)
		return
	}
	append(out, m)
}

// Compiles a mode (`compileMode`).
@(private = "file")
compile_mode :: proc(language: ^Language, m: ^Mode, parent: ^Mode) {
	if m.is_compiled {
		return
	}
	assert(!(.Return_End in m.flags && .Exclude_End in m.flags), "a mode gives its end back or keeps it out, not the two")
	assert(!(.Skip in m.flags && .Return_End in m.flags), "a mode that is skipped does not give its end back")
	m.before_begin = nil

	// `beginKeywords`.
	if parent != nil && m.begin_keywords != "" {
		words := strings.split(m.begin_keywords, " ")
		m.begin = Pattern {
			match  = begin_keywords_match,
			before = .Word,
			first  = first_of_words(words),
			words  = words,
			groups = 1,
		}
		m.before_begin = skip_if_has_preceding_dot
		if m.keywords == nil {
			lists := make([]Keyword_List, 1)
			lists[0] = {scope = {.Keyword}, words = words}
			m.keywords = new_clone(Keywords{lists = lists})
		}
		m.begin_keywords = ""
	}

	m.is_compiled = true
	m.id = language.modes
	language.modes += 1

	m.keyword_pattern = Pattern{match = word_run, first = set("\\w")}
	if m.keywords != nil {
		if m.keywords.pattern.match != nil {
			m.keyword_pattern = m.keywords.pattern
		}
		compile_keywords(m.keywords, language.fold)
	}
	if m.sub_language != "" {
		m.sub_grammar = grammar_of(m.sub_language)
	}

	if parent != nil {
		if m.begin.match == nil {
			m.begin = ANYWHERE
		}
		if m.end.match == nil && .Ends_With_Parent not_in m.flags {
			m.end = ANYWHERE
		}
		ends := make([dynamic]^Pattern)
		if m.end.match != nil {
			append(&ends, &m.end)
		}
		if .Ends_With_Parent in m.flags {
			append(&ends, ..parent.terminator_end)
		}
		m.terminator_end = ends[:]
	}

	if language.fold != .None {
		for pattern in ([?]^Pattern{&m.begin, &m.end, &m.illegal, &m.keyword_pattern}) {
			pattern.fold = language.fold
			pattern.first = fold_first(pattern.first, language.fold)
		}
	}

	contains := make([dynamic]^Mode)
	for c in m.contains {
		expand_or_clone_mode(c == SELF ? m : c, &contains)
	}
	m.contains = contains[:]
	for c in m.contains {
		compile_mode(language, c, m)
	}

	if m.starts != nil {
		compile_mode(language, m.starts, parent)
	}

	build_mode_rules(m)
}

// The patterns that the engine looks for in a mode (`buildModeRegex`),
// and the table of their first bytes.
@(private = "file")
build_mode_rules :: proc(m: ^Mode) {
	rules := make([dynamic]Mode_Rule)
	// The pattern of each rule, for where the engine tries it; the ends
	// of a mode are more than one pattern, and then only their first
	// bytes are known.
	Tried :: struct {
		first:  First,
		before: Before,
		second: Second,
	}
	tried := make([dynamic]Tried, context.temp_allocator)
	for c in m.contains {
		append(&rules, Mode_Rule{kind = .Begin, mode = c})
		append(&tried, Tried{c.begin.first, c.begin.before, c.begin.second})
	}
	m.count = len(rules)
	if len(m.terminator_end) == 1 {
		pattern := m.terminator_end[0]
		append(&rules, Mode_Rule{kind = .End})
		append(&tried, Tried{pattern.first, pattern.before, pattern.second})
	} else if len(m.terminator_end) > 1 {
		first: First
		for pattern in m.terminator_end {
			first = either_first(first, pattern.first)
		}
		append(&rules, Mode_Rule{kind = .End})
		append(&tried, Tried{first = first})
	}
	if m.illegal.match != nil {
		append(&rules, Mode_Rule{kind = .Illegal})
		append(&tried, Tried{m.illegal.first, m.illegal.before, m.illegal.second})
	}
	assert(len(rules) <= 64, "a mode has at most 64 rules: the table has one bit for each")
	m.rules = rules[:]
	m.table = new([257]u64)
	for &rule, i in tried {
		bit := u64(1) << uint(i)
		add_rule(m.table[:256], rule.first, bit)
		if rule.first.end {
			m.table[256] |= bit
		}
		switch rule.before {
		case .Anywhere:
		case .Line:
			m.line_rules |= bit
		case .Word:
			m.word_rules |= bit
		}
		if rule.second.set && m.second == nil {
			m.second = new(Second_Table)
		}
	}
	if m.second != nil {
		// The rules that know nothing of their second byte.
		free: u64
		for rule, i in tried {
			if !rule.second.set {
				free |= 1 << uint(i)
			}
		}
		for &sure in m.second.sure {
			sure = free
		}
		for &rule, i in tried {
			if !rule.second.set {
				continue
			}
			bit := u64(1) << uint(i)
			add_rule(m.second.sure[:], rule.second.sure, bit)
			add_rule(m.second.bytes[:], rule.second.bytes, bit)
		}
	}
}

// Adds the bit of a rule to the entry of each byte of a set. Each byte
// of the set, and not each byte that there is: a set has a few bytes,
// and a grammar has some thousand sets.
@(private = "file")
add_rule :: proc(table: []u64, bytes: First, bit: u64) {
	for word, part in bytes.bytes {
		for rest := word; rest != 0; rest &= rest - 1 {
			table[part * 64 + int(intrinsics.count_trailing_zeros(rest))] |= bit
		}
	}
}
