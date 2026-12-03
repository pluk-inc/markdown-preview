// The engine: a port of the core loop of the upstream (`_highlight` in
// the main file of its `src`) and of the search for the next match of a mode
// (`MultiRegex` and `ResumableMultiRegex` in `src/lib/mode_compiler.js`).
//
// The engine walks the text with a stack of modes. In the top mode it
// looks for the nearest place where one of the rules of the mode matches
// (the start of a mode that it contains, its end, its `illegal`); of two
// rules that match at the same place the first in the order of the mode
// wins. The text before the match goes to the buffer of the mode
// (`mode_buffer`), which goes out with the keywords of the mode marked
// when a mode starts or ends. The procedures have the names of the
// functions of the upstream and do the same steps in the same order.
//
// The app calls the upstream with `ignoreIllegals`, so a match of
// `illegal` does not stop the work; but it is still a match: its text is
// passed over, which can hide the start of another rule in it.
//
// The buffer of the upstream is a string. Here it is a range of the
// source: all that the upstream adds to the buffer is the next text of
// the source, in order.
//
// The limit of work. The upstream has no limit: an expression of a
// grammar can read far from each place of a text and find nothing, and
// then its time grows with the square of the length. Here the engine
// counts its work: one for each try of a pattern at a place, and the
// bytes that a matcher says it read to no result (`Match.work`). After
// `WORK_FOR_A_BYTE` for each byte of the text and `WORK_AT_LEAST` more,
// it stops: the scopes that are open close and the rest of the text is
// plain. A text that people write stays far below the limit (the tests
// have the numbers).
package syntax

import "../../src/extension"
import "base:intrinsics"

WORK_FOR_A_BYTE :: 64
WORK_AT_LEAST :: 1 << 16

// `MAX_ITERATIONS` of the last check of `process_lexeme`.
@(private = "file")
ITERATIONS_BEFORE_THE_CHECK :: 100000

// A match of the rules of a mode (`EnhancedMatch`).
@(private = "file")
Found :: struct {
	ok:       bool,
	kind:     Rule_Kind,
	rule:     ^Mode, // of `Begin`: the mode that starts
	index:    int,
	end:      int,
	// The number of the rule among the rules that were tried (`position`).
	position: int,
}

@(private = "file")
State :: struct {
	language:                     ^Language,
	// The text that the language reads: the whole text, or the text of a
	// mode of another language (`Mode.sub_language`), which starts at
	// the byte `offset` of the whole text.
	text:                         string,
	offset:                       int,
	// The stack of modes; the last is `top`, and the one before a mode is
	// its `parent`. The first is the language.
	stack:                        [dynamic]^Mode,
	emitter:                      ^Emitter,
	// `modeBuffer`: bytes of the text.
	mode_buffer:                  [2]int,
	index:                        int,
	iterations:                   int,
	resume_scan_at_same_position: bool,
	// `regexIndex` of the matcher of the top mode: the first rule that is
	// tried.
	regex_index:                  int,
	// `lastMatch`.
	last_match:                   struct {
		set:   bool,
		kind:  Rule_Kind,
		index: int,
	},
	data:                         []Mode_Data,
	// `continuations`: where each language inside this one stopped.
	continuations:                [dynamic]Continuation,
	m:                            Match,
	// The work of this text, and the work that was done before it
	// started (`Limit.work` then).
	work:                         int,
	work_before:                  int,
	// Stops the work: the error of the upstream for a loop with no end.
	failed:                       bool,
	limit:                        ^Limit,
	// Each rule is tried at each place, with no table of first bytes: for
	// the tests, which check the tables with it.
	all_rules:                    bool,
}

// The limit of work of a call, which the languages inside a language
// share with it.
@(private = "file")
Limit :: struct {
	// The work that is done, without that of the texts that are not at
	// their end (`State.work`).
	work:  int,
	most:  int,
	// The work is past the limit.
	over:  bool,
	// The number of languages that are open, one inside the other.
	depth: int,
}

// The most languages one inside the other. A text of pages and scripts
// that are each in the other again and again goes this deep and no
// deeper: the text further in is plain.
@(private = "file")
DEPTH_AT_MOST :: 32

// Where a language inside another stopped at the end of a piece of its
// text: the next piece goes on from there (`continuations` of the
// upstream, which keeps the top mode with its parents).
@(private = "file")
Continuation :: struct {
	grammar: ^Grammar,
	stack:   [dynamic]^Mode,
	data:    []Mode_Data,
}

// The runs of a text in a language: `highlight` of the upstream with
// `ignoreIllegals`, and the colors of the web page for its result.
// `options` marks the options of a shell command too. `all_rules` is for
// the tests (`State.all_rules`). It gives the work that it counted.
highlight :: proc(language: ^Language, text: string, runs: ^[dynamic]extension.Run, options := false, all_rules := false) -> (work: int) {
	emitter: Emitter
	emitter_make(&emitter, text, runs, options)
	limit := Limit {
		most = len(text) * WORK_FOR_A_BYTE + WORK_AT_LEAST,
	}
	highlight_text(language, text, 0, &emitter, &limit, nil, all_rules)
	return limit.work
}

// `_highlight` of the upstream: the text `text`, which is at the byte
// `offset` of the whole text, in a language. With a continuation, the
// language goes on from where it stopped, and stops there again.
@(private = "file")
highlight_text :: proc(language: ^Language, text: string, offset: int, emitter: ^Emitter, limit: ^Limit, continuation: ^Continuation, all_rules: bool) {
	st: State
	st.language = language
	st.text = text
	st.offset = offset
	st.all_rules = all_rules
	st.emitter = emitter
	st.limit = limit
	st.work_before = limit.work
	st.stack = make([dynamic]^Mode, 0, 16, context.temp_allocator)
	if continuation != nil && len(continuation.stack) > 0 {
		append(&st.stack, ..continuation.stack[:])
		st.data = continuation.data
	} else {
		append(&st.stack, language.root)
		st.data = make([]Mode_Data, language.modes, context.temp_allocator)
	}
	// The scopes that this text opens close at its end; the scopes around
	// it stay.
	open_before := len(emitter.stack)
	// `processContinuations`: the scopes of the modes that are open.
	for mode in st.stack[1:] {
		if mode.scope != {} {
			open_node(emitter, mode.scope)
		}
	}
	defer {
		limit.work = work_done(&st)
		if continuation != nil {
			clear(&continuation.stack)
			append(&continuation.stack, ..st.stack[:])
			continuation.data = st.data
		}
	}

	for {
		st.iterations += 1
		if st.resume_scan_at_same_position {
			// Only the rules that did not match before are tried now.
			st.resume_scan_at_same_position = false
		} else {
			st.regex_index = 0
		}
		// A turn that finds a match at its first try has no try that
		// fails, where `multi_exec` looks at the limit: a mode that starts
		// with no text and has itself in it would start with no end.
		limit.over ||= over_the_limit(&st)
		match: Found
		if !limit.over {
			match = exec(&st)
		}
		if limit.over || st.failed {
			// The limit of work: what is found so far stays, and the rest
			// of the text is plain. The same for the error of the upstream
			// in a language inside another.
			st.mode_buffer[1] = max(min(st.index, len(text)), st.mode_buffer[0])
			process_buffer(&st)
			close_to(emitter, open_before)
			text_out(&st, st.mode_buffer[1], len(text))
			close_to(emitter, open_before)
			return
		}
		if !match.ok {
			break
		}
		st.mode_buffer[1] = match.index
		processed_count := process_lexeme(&st, match)
		if st.failed {
			if offset == 0 && open_before == 0 && len(text) == len(emitter.source) {
				// The error of the upstream: its result is the text alone.
				plain_text(emitter)
				return
			}
			continue
		}
		st.index = match.index + processed_count
	}
	st.mode_buffer[1] = len(text)
	process_buffer(&st)
	close_to(emitter, open_before)
}

// The work so far: what was done before this text, the tries of this
// text, and what its matchers read to no result.
@(private = "file")
work_done :: #force_inline proc(st: ^State) -> int {
	return st.work_before + st.work + st.m.work
}

// The work so far is past the limit.
@(private = "file")
over_the_limit :: #force_inline proc(st: ^State) -> bool {
	return work_done(st) > st.limit.most
}

// Text of the language goes out: bytes of its own text.
@(private = "file")
text_out :: #force_inline proc(st: ^State, start, end: int) {
	add_text(st.emitter, st.offset + start, st.offset + end)
}

@(private = "file")
top :: #force_inline proc(st: ^State) -> ^Mode {
	return st.stack[len(st.stack) - 1]
}

// `modeBuffer += text`: the buffer grows by the next bytes of the source.
@(private = "file")
buffer_add :: #force_inline proc(st: ^State, length: int) {
	st.mode_buffer[1] = min(st.mode_buffer[1] + length, len(st.text))
}

// The character at a place goes to the buffer; at the end of the text,
// nothing does. It gives how far the place goes forward: one at least.
@(private = "file")
skip_character :: proc(st: ^State, at: int) -> int {
	n := max(char_length(st.text, at), 1)
	buffer_add(st, n)
	return n
}

// `modeBuffer = text`.
@(private = "file")
buffer_set :: #force_inline proc(st: ^State, start, end: int) {
	st.mode_buffer = {start, end}
}

// `modeBuffer = ''`: the next text starts where the buffer ended.
@(private = "file")
buffer_clear :: #force_inline proc(st: ^State) {
	st.mode_buffer[0] = st.mode_buffer[1]
}

// The end of a mode, of the patterns that end it: the first of them that
// matches. The groups of a pattern are numbered after those of the
// patterns before it, as in the one expression of the upstream.
@(private = "file")
terminator_match :: proc(mode: ^Mode, text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	offset := 0
	for pattern in mode.terminator_end {
		m.pattern = pattern
		end, ok = pattern.match(text, at, m)
		if ok {
			if offset > 0 {
				for i := GROUPS - 1; i >= 1; i -= 1 {
					m.groups[i] = i - offset >= 1 && i - offset <= pattern.groups ? m.groups[i - offset] : {-1, -1}
				}
			}
			return end, true
		}
		offset += pattern.groups
	}
	return at, false
}

// The nearest match of the rules of a mode from the rule `first_rule` on,
// at `from` or after it (`MultiRegex.exec`): the first place where a rule
// matches, and the first rule in order there. With `only_here` the place
// `from` alone is tried.
@(private = "file")
multi_exec :: proc(st: ^State, mode: ^Mode, first_rule: int, from: int, only_here := false) -> (found: Found) {
	if first_rule >= len(mode.rules) || from > len(st.text) {
		return
	}
	text := st.text
	tried: u64 = max(u64) << uint(first_rule)
	// For the tests: each rule, and not only those of the table.
	every: u64
	if st.all_rules {
		every = tried & (len(mode.rules) == 64 ? max(u64) : (1 << uint(len(mode.rules))) - 1)
	}
	m := &st.m
	// The rules that ask something of the byte before a place (`Before`).
	asks := mode.line_rules | mode.word_rules
	table := mode.table
	for at := from; at <= len(text); at += 1 {
		mask: u64
		if at < len(text) {
			b := text[at]
			if b & 0xc0 == 0x80 {
				// Inside a character: no match starts here.
				continue
			}
			mask = table[b] & tried
			if mask & asks != 0 && at > 0 {
				before := text[at - 1]
				if !ends_a_line(before) {
					mask &~= mode.line_rules
				}
				if is_word(before) && is_word(b) {
					mask &~= mode.word_rules
				}
			}
			if mode.second != nil && at + 1 < len(text) {
				mask &= mode.second.sure[b] | mode.second.bytes[text[at + 1]]
			}
		} else {
			mask = table[256] & tried
			if mask & mode.line_rules != 0 && at > 0 && !ends_a_line(text[at - 1]) {
				mask &~= mode.line_rules
			}
		}
		mask |= every
		for mask != 0 {
			i := int(intrinsics.count_trailing_zeros(mask))
			mask &= mask - 1
			rule := mode.rules[i]
			end: int
			ok: bool
			st.work += 1
			switch rule.kind {
			case .Begin:
				m.pattern = &rule.mode.begin
				end, ok = rule.mode.begin.match(text, at, m)
			case .End:
				end, ok = terminator_match(mode, text, at, m)
			case .Illegal:
				m.pattern = &mode.illegal
				end, ok = mode.illegal.match(text, at, m)
			}
			if ok {
				return {ok = true, kind = rule.kind, rule = rule.mode, index = at, end = end, position = i - first_rule}
			}
			if over_the_limit(st) {
				st.limit.over = true
				return
			}
		}
		if only_here {
			return
		}
	}
	return
}

// The byte before a place can be the end of a line: a line feed, a
// carriage return, or the last byte of a character that is not ASCII
// (U+2028 and U+2029 end a line too).
@(private = "file")
ends_a_line :: #force_inline proc "contextless" (b: u8) -> bool {
	return b == '\n' || b == '\r' || b >= 0x80
}

// The next match of the top mode (`ResumableMultiRegex.exec`). After a
// match that a callback said is none, the upstream tries the rules after
// that rule at the same place, and, when none of them matches there, all
// the rules from the next place on.
@(private = "file")
exec :: proc(st: ^State) -> Found {
	mode := top(st)
	result: Found
	if st.regex_index == 0 {
		result = multi_exec(st, mode, 0, st.index)
	} else {
		// The upstream looks from here to the end and then throws a later
		// match away; the place here alone is the same.
		result = multi_exec(st, mode, st.regex_index, st.index, only_here = true)
		if !result.ok && !st.limit.over {
			result = multi_exec(st, mode, 0, st.index + max(char_length(st.text, st.index), 1))
		}
	}
	if result.ok {
		st.regex_index += result.position + 1
		if st.regex_index == mode.count {
			// Wrap around: all the rules again.
			st.regex_index = 0
		}
	}
	return result
}

// `processKeywords`: the text of the buffer goes out, with each word of
// the keywords of the top mode in its scope.
@(private = "file")
process_keywords :: proc(st: ^State) {
	start, end := st.mode_buffer[0], st.mode_buffer[1]
	mode := top(st)
	if mode.keywords == nil {
		text_out(st, start, end)
		return
	}
	// The pattern reads the buffer alone, as the upstream gives it the
	// string of the buffer: a word boundary at the start of the buffer
	// does not see the text before it.
	buffer := st.text[start:end]
	pattern := &mode.keyword_pattern
	st.m.pattern = pattern
	last_index := 0
	lowered: [64]u8 = ---
	for at := 0; at < len(buffer); {
		if !first_has(&pattern.first, buffer[at]) {
			at += 1
			continue
		}
		word_end, ok := pattern.match(buffer, at, &st.m)
		if !ok || word_end == at {
			// A try that fails is work, as one of a rule is, and with it
			// what the pattern says it read to no result: past the limit
			// the rest of the buffer has no keyword, and the engine stops
			// at its next turn.
			st.work += 1
			if over_the_limit(st) {
				st.limit.over = true
				break
			}
			at += 1
			continue
		}
		word := buffer[at:word_end]
		if pattern.fold != .None {
			word = small_letters(word, &lowered)
		}
		if scope, known := mode.keywords.table[word]; known && scope != {} {
			text_out(st, start + last_index, start + at)
			emit_keyword(st, start + at, start + word_end, scope)
			last_index = word_end
		}
		at = word_end
	}
	text_out(st, start + last_index, end)
}

// A word in small letters, as the script engine of the web page makes
// them (`toLowerCase`) for the words that a keyword pattern can match:
// the letters of ASCII, and U+212A, whose small letter is "k". A word of
// more bytes than `buffer` is no keyword.
@(private = "file")
small_letters :: proc(word: string, buffer: ^[64]u8) -> string {
	if len(word) > len(buffer) {
		return ""
	}
	n := 0
	for i := 0; i < len(word); i += 1 {
		b := word[i]
		if same, _ := fold_letter_at(word, i); same == 'k' {
			b = 'k'
			i += 2
		}
		buffer[n] = lower(b)
		n += 1
	}
	return string(buffer[:n])
}

// `processSubLanguage`: the text of the buffer is text of another
// language, which goes on from where its last text in this language
// stopped. The upstream puts the result in a span that names the
// language; the span has no color, so no scope opens for it here. A
// language that the package does not have gives plain text, as one that
// the upstream does not have.
@(private = "file")
process_sub_language :: proc(st: ^State) {
	start, end := st.mode_buffer[0], st.mode_buffer[1]
	if end <= start {
		return
	}
	grammar := top(st).sub_grammar
	language := grammar != nil && st.limit.depth < DEPTH_AT_MOST && !st.limit.over ? language_of(grammar) : nil
	if language == nil {
		text_out(st, start, end)
		return
	}
	continuation: ^Continuation
	for &known in st.continuations {
		if known.grammar == grammar {
			continuation = &known
		}
	}
	if continuation == nil {
		if st.continuations == nil {
			st.continuations = make([dynamic]Continuation, 0, 2, context.temp_allocator)
		}
		append(&st.continuations, Continuation{grammar = grammar, stack = make([dynamic]^Mode, 0, 8, context.temp_allocator)})
		continuation = &st.continuations[len(st.continuations) - 1]
	}
	st.limit.work = work_done(st)
	st.limit.depth += 1
	highlight_text(language, st.text[start:end], st.offset + start, st.emitter, st.limit, continuation, st.all_rules)
	st.limit.depth -= 1
	st.work_before = st.limit.work - st.work - st.m.work
}

// `processBuffer`.
@(private = "file")
process_buffer :: proc(st: ^State) {
	if top(st).sub_language != "" {
		process_sub_language(st)
	} else {
		process_keywords(st)
	}
	buffer_clear(st)
}

// `emitKeyword`: text in a scope.
@(private = "file")
emit_keyword :: proc(st: ^State, start, end: int, scope: Scope) {
	if end <= start {
		return
	}
	open_node(st.emitter, scope)
	text_out(st, start, end)
	close_node(st.emitter)
}

// `emitMultiClass`: each piece of a match in the scope of the piece; a
// piece with no scope is text of the top mode, with its keywords.
@(private = "file")
emit_multi_class :: proc(st: ^State, scopes: []Scope, groups: ^[GROUPS][2]int) {
	for scope, i in scopes {
		piece := groups[i + 1]
		if piece[0] < 0 {
			continue
		}
		if scope != {} {
			emit_keyword(st, piece[0], piece[1], scope)
		} else {
			buffer_set(st, piece[0], piece[1])
			process_keywords(st)
			buffer_clear(st)
		}
	}
}

// `startNewMode`.
@(private = "file")
start_new_mode :: proc(st: ^State, mode: ^Mode, groups: ^[GROUPS][2]int) {
	if mode.scope != {} {
		open_node(st.emitter, mode.scope)
	}
	if mode.begin_scope != {} {
		// The scope of the start is around the match of the start alone.
		emit_keyword(st, st.mode_buffer[0], st.mode_buffer[1], mode.begin_scope)
		buffer_clear(st)
	} else if mode.begin_scopes != nil {
		// At this point the buffer is the match alone.
		end := st.mode_buffer[1]
		emit_multi_class(st, mode.begin_scopes, groups)
		buffer_set(st, end, end)
	}
	append(&st.stack, mode)
}

// `endOfMode`: the mode of the stack that the match ends, as its place
// in the stack; -1 for none. The upstream tries the end of a mode on the
// text from the match on, as a text of its own: the pattern does not see
// what is before the match.
@(private = "file")
end_of_mode :: proc(st: ^State, level: int, match: Found) -> int {
	mode := st.stack[level]
	matched := false
	if mode.end.match != nil {
		// Only what a matcher reads before it writes is set, and not the
		// groups: the answers that are kept have no owner and no text.
		scratch: Match = ---
		scratch.work = 0
		scratch.oldest = 0
		scratch.memos = {}
		scratch.far = {}
		scratch.places = {}
		scratch.pattern = &mode.end
		_, matched = mode.end.match(st.text[match.index:], 0, &scratch)
		st.work += 1 + scratch.work
	}
	if matched {
		if mode.on_end != nil {
			if mode.on_end(st.text, match.index, match.end, &st.m, &st.data[mode.id]) {
				matched = false
			}
		}
		if matched {
			ended := level
			for ended > 0 && (.Ends_Parent in st.stack[ended].flags) {
				ended -= 1
			}
			return ended
		}
	}
	// Even when `on_end` says that the match is none, the match can be
	// the end of a parent.
	if .Ends_With_Parent in mode.flags && level > 0 {
		return end_of_mode(st, level - 1, match)
	}
	return -1
}

// `doIgnore`: a match that a callback said is none.
@(private = "file")
do_ignore :: proc(st: ^State, match: Found) -> int {
	if st.regex_index == 0 {
		// No more rules to try here: one character forward.
		return skip_character(st, match.index)
	}
	// More rules to try at this very place.
	st.resume_scan_at_same_position = true
	return 0
}

// `doBeginMatch`: the start of a mode. It gives how far the place in the
// text goes forward.
@(private = "file")
do_begin_match :: proc(st: ^State, match: Found) -> int {
	length := match.end - match.index
	new_mode := match.rule

	// First the callback of the compile step, then the one of the grammar.
	for callback in ([2]Callback{new_mode.before_begin, new_mode.on_begin}) {
		if callback == nil {
			continue
		}
		if callback(st.text, match.index, match.end, &st.m, &st.data[new_mode.id]) {
			return do_ignore(st, match)
		}
	}

	if .Skip in new_mode.flags {
		buffer_add(st, length)
	} else {
		if .Exclude_Begin in new_mode.flags {
			buffer_add(st, length)
		}
		process_buffer(st)
		if .Return_Begin not_in new_mode.flags && .Exclude_Begin not_in new_mode.flags {
			buffer_set(st, match.index, match.end)
		}
	}
	start_new_mode(st, new_mode, &st.m.groups)
	return .Return_Begin in new_mode.flags ? 0 : length
}

// `doEndMatch`: the end of a mode, when the match is one (`ok`).
@(private = "file")
do_end_match :: proc(st: ^State, match: Found) -> (processed: int, ok: bool) {
	length := match.end - match.index
	end_level := end_of_mode(st, len(st.stack) - 1, match)
	if end_level < 0 {
		return 0, false
	}

	origin := top(st)
	if origin.end_scope != {} {
		process_buffer(st)
		emit_keyword(st, match.index, match.end, origin.end_scope)
		buffer_set(st, match.end, match.end)
	} else if origin.end_scopes != nil {
		process_buffer(st)
		emit_multi_class(st, origin.end_scopes, &st.m.groups)
		buffer_set(st, match.end, match.end)
	} else if .Skip in origin.flags {
		buffer_add(st, length)
	} else {
		if !(.Return_End in origin.flags || .Exclude_End in origin.flags) {
			buffer_add(st, length)
		}
		process_buffer(st)
		if .Exclude_End in origin.flags {
			buffer_set(st, match.index, match.end)
		}
	}
	end_mode := st.stack[end_level]
	for {
		if top(st).scope != {} {
			close_node(st.emitter)
		}
		pop(&st.stack)
		if len(st.stack) == end_level {
			break
		}
	}
	if end_mode.starts != nil {
		start_new_mode(st, end_mode.starts, &st.m.groups)
	}
	return .Return_End in origin.flags ? 0 : length, true
}

// `processLexeme`: one match. It gives how far the place in the text goes
// forward from the start of the match.
@(private = "file")
process_lexeme :: proc(st: ^State, match: Found) -> int {
	length := match.end - match.index

	// A match of no length that the engine is stuck on: the end of a mode
	// at the place where the mode started. One character goes to the
	// buffer and the place goes forward.
	if st.last_match.set && st.last_match.kind == .Begin && match.kind == .End && st.last_match.index == match.index && length == 0 {
		return skip_character(st, match.index)
	}
	st.last_match = {set = true, kind = match.kind, index = match.index}

	switch match.kind {
	case .Begin:
		return do_begin_match(st, match)
	case .End:
		if processed, ok := do_end_match(st, match); ok {
			return processed
		}
	case .Illegal:
		// `ignoreIllegals`: the match stops nothing. One of no length is
		// the end of a line or of the text; the character there (if any)
		// goes to the buffer so that it is not lost.
		if length == 0 {
			return skip_character(st, match.index)
		}
	}

	// The last check of the upstream for a loop with no end: far more
	// turns than the place in the text explains.
	if st.iterations > ITERATIONS_BEFORE_THE_CHECK && st.iterations > match.index * 3 {
		st.failed = true
		return 0
	}

	// Here for a match of `illegal`, and for an end that was none (a
	// callback said so): the text of the match goes to the buffer.
	buffer_add(st, length)
	return length
}
