package syntax

import "../../src/extension"
import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"
import "core:sys/posix"
import "core:testing"
import "core:thread"
import "core:time"

// The expected runs of a language: what the web page shows for each
// case (`oracle/make.mjs`).
@(private = "file")
Expected :: struct {
	version: string,
	roles:   []string,
	cases:   []struct {
		name:   string,
		source: string,
		runs:   [][4]int,
	},
}

// The files of `oracle/expected`: one for each language, with the name
// of the language, and the rules of the style sheet.
@(private = "file")
EXPECTED_FILES := #load_directory("oracle/expected")

@(private = "file")
RULES_FILE :: "rules.json"

// The Swift source of the app that has the style sheet of the web page.
// The test reads it when it runs, not when it is compiled: the build of
// the app copies this folder to another place, where a file of the app
// is not beside it, and the compiler reads the loads of a test file in
// each build.
@(private = "file")
SHEET_SOURCE :: #directory + "/../../../macos/md-preview/Rendering/MarkdownHTML+Highlight.swift"

@(private = "file")
Expected_Language :: struct {
	language: string,
	data:     []u8,
}

// The expected runs of each language.
@(private = "file")
expected_languages :: proc(allocator := context.allocator) -> []Expected_Language {
	out := make([dynamic]Expected_Language, allocator)
	for file in EXPECTED_FILES {
		if file.name != RULES_FILE {
			append(&out, Expected_Language{language = strings.trim_suffix(file.name, ".json"), data = file.data})
		}
	}
	return out[:]
}

// The first place where two lists of runs differ, as a text; "" when
// they are equal.
@(private = "file")
difference :: proc(source: string, expected: [][4]int, made: []extension.Run) -> string {
	for i in 0 ..< max(len(expected), len(made)) {
		want: [4]int = {-1, -1, -1, -1}
		got: [4]int = {-1, -1, -1, -1}
		if i < len(expected) {
			want = expected[i]
		}
		if i < len(made) {
			got = {int(made[i].start), int(made[i].end), int(made[i].role), int(transmute(u8)made[i].flags)}
		}
		if want == got {
			continue
		}
		at := want[0] >= 0 && (got[0] < 0 || want[0] <= got[0]) ? want[0] : got[0]
		from := max(at - 30, 0)
		to := min(at + 40, len(source))
		return fmt.tprintf("run %d at byte %d: expected %v, made %v, near %q", i, at, want, got, source[from:to])
	}
	return ""
}

// Each case of the oracle gives the runs of the web page, for each
// ported language; and the same runs when each rule is tried at each
// place, which says that the tables of first bytes lose no match.
@(test)
test_the_runs_are_those_of_the_web_page :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	languages := expected_languages(context.temp_allocator)
	// A grammar with no file would have no test.
	testing.expect_value(t, len(languages), len(grammars))
	for entry in languages {
		g := grammar_of(entry.language)
		if !testing.expectf(t, g != nil, "%s has expected runs and no grammar", entry.language) {
			continue
		}
		language := language_of(g)
		expected: Expected
		if err := json.unmarshal(entry.data, &expected, allocator = context.temp_allocator); err != nil {
			testing.expectf(t, false, "%s: the expected runs do not read: %v", entry.language, err)
			continue
		}
		for role, i in expected.roles {
			testing.expect_value(t, strings.to_lower(fmt.tprint(extension.Role(i)), context.temp_allocator), strings.to_lower(replaced(role), context.temp_allocator))
		}
		equal, shown := 0, 0
		most_work: f64
		made := make([dynamic]extension.Run)
		defer delete(made)
		for c in expected.cases {
			// What `runs` does for a text that is not empty, with the work
			// that it counted.
			clear(&made)
			if len(c.source) > 0 {
				work := highlight(language, c.source, &made, g.options)
				most_work = max(most_work, f64(work) / f64(len(c.source)))
			}
			text := difference(c.source, c.runs, made[:])
			if text == "" && len(c.source) > 0 {
				// The same with no table of first bytes.
				clear(&made)
				highlight(language, c.source, &made, g.options, all_rules = true)
				text = difference(c.source, c.runs, made[:])
				if text != "" {
					text = fmt.tprintf("with each rule at each place the runs are right, so a table of first bytes is wrong: %s", text)
				}
			}
			if text == "" {
				equal += 1
			} else if shown < 5 {
				shown += 1
				fmt.printfln("%s %s: %s", entry.language, c.name, text)
			}
		}
		fmt.printfln("%s: %d of %d equal (the most work for a byte: %.1f of %d)", entry.language, equal, len(expected.cases), most_work, WORK_FOR_A_BYTE)
		testing.expectf(t, equal == len(expected.cases), "%s: %d of %d cases differ", entry.language, len(expected.cases) - equal, len(expected.cases))
	}
}

// A pattern that says where it does not match (`Pattern.before`,
// `Pattern.second`) says the truth: its procedure gives no match at each
// such place of each text of the oracle. The engine does not call the
// procedure there, so a mark that says too much loses a match with no
// other sign. Each pattern of each mode of a language is asked, also
// where the engine is never in that mode.
@(test)
test_a_pattern_does_not_match_where_its_marks_say_so :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	marked := 0
	for entry in expected_languages(context.temp_allocator) {
		g := grammar_of(entry.language)
		if g == nil {
			continue
		}
		expected: Expected
		if json.unmarshal(entry.data, &expected, allocator = context.temp_allocator) != nil {
			continue
		}
		// Each mode that a rule can start, from the first one.
		seen := make(map[^Mode]bool, context.temp_allocator)
		modes := make([dynamic]^Mode, context.temp_allocator)
		append(&modes, language_of(g).root)
		for i := 0; i < len(modes); i += 1 {
			mode := modes[i]
			next := make([dynamic]^Mode, context.temp_allocator)
			for rule in mode.rules {
				if rule.mode != nil {
					append(&next, rule.mode)
				}
			}
			if mode.starts != nil {
				append(&next, mode.starts)
			}
			for found in next {
				if !seen[found] {
					seen[found] = true
					append(&modes, found)
				}
			}
			for pattern in ([?]^Pattern{&mode.begin, &mode.end, &mode.illegal}) {
				if pattern.match == nil || (pattern.before == .Anywhere && pattern.second == nil) {
					continue
				}
				marked += 1
				wrong := 0
				for c in expected.cases {
					text := c.source
					m: Match
					m.pattern = pattern
					for at in 0 ..= len(text) {
						if at < len(text) && text[at] & 0xc0 == 0x80 {
							continue
						}
						left_out := false
						switch pattern.before {
						case .Anywhere:
						case .Line:
							left_out = !at_line_start(text, at)
						case .Word:
							left_out = at > 0 && at < len(text) && is_word(text[at - 1]) && is_word(text[at])
						}
						if second := pattern.second; second != nil && at + 1 < len(text) {
							left_out ||= !first_has(&second.sure, text[at]) && !first_has(&second.bytes, text[at + 1])
						}
						if !left_out {
							continue
						}
						if _, ok := pattern.match(text, at, &m); ok && wrong < 3 {
							wrong += 1
							testing.expectf(t, false, "%s %s: a pattern with the mark %v matches at byte %d, near %q", entry.language, c.name, pattern.before, at, text[max(at - 20, 0):min(at + 20, len(text))])
						}
					}
				}
			}
		}
	}
	// The marks are there: a test of no pattern would say nothing.
	testing.expect(t, marked >= 79, "the patterns with a mark")
}

// Each word that the list of languages of the app writes in a fence, or
// takes as another name of a language (`CodeLanguageCatalog` of the
// host), has colors: the list says that a block with such a word has
// that language already.
@(test)
test_the_words_of_the_list_of_the_app_have_colors :: proc(t: ^testing.T) {
	words := [?]string {
		"bash", "shell", "sh", "zsh", "console", "c", "h", "cpp", "cc", "hpp", "csharp", "cs", "css", "scss",
		"go", "golang", "hcl", "terraform", "tf", "html", "htm", "xml", "java", "javascript", "js", "jsx", "node",
		"json", "jsonc", "kotlin", "kt", "objective-c", "objc", "objectivec", "text", "txt", "plaintext",
		"python", "py", "ruby", "rb", "rust", "rs", "sql", "swift", "toml", "typescript", "ts", "tsx", "yaml", "yml",
		"diff", "patch", "graphql", "gql", "ini", "less", "lua", "makefile", "make", "mk", "markdown", "md",
		"perl", "pl", "php", "php-template", "python-repl", "pycon", "r", "shellsession", "vbnet", "vb", "wasm", "scala",
	}
	for word in words {
		testing.expectf(t, grammar_of(word) != nil, "%q has no grammar", word)
	}
}

@(private = "file")
replaced :: proc(role: string) -> string {
	out, _ := strings.replace_all(role, "-", "_", context.temp_allocator)
	return out
}

// The rules of the style sheet of the web page, as the oracle read them
// (`oracle/expected/rules.json`), are the table `RULES`: the same rules
// in the same order. The file has the text of the style sheet that the
// oracle read too, and that text is the one of the Swift source now
// (`MarkdownHTML.highlightThemeCSS`): a change of the style sheet fails
// here until `oracle/make.mjs` made the file again, and then until the
// table has the change.
@(test)
test_the_rules_are_those_of_the_style_sheet :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	Sheet :: struct {
		sheet: string,
		rules: []struct {
			above: []string,
			own:   []string,
			role:  int,
			flags: int,
		},
	}
	sheet: Sheet
	rules: []u8
	for file in EXPECTED_FILES {
		if file.name == RULES_FILE {
			rules = file.data
		}
	}
	err := json.unmarshal(rules, &sheet, allocator = context.temp_allocator)
	testing.expect(t, err == nil)
	start := strings.concatenate({"highlightThemeCSS = \"\"\"\n", sheet.sheet, "\n"}, context.temp_allocator)
	bytes, read_err := os.read_entire_file(SHEET_SOURCE, context.temp_allocator)
	if !testing.expectf(t, read_err == nil, "cannot read %s", SHEET_SOURCE) {
		return
	}
	source := string(bytes)
	found := strings.index(source, start)
	testing.expect(
		t,
		len(sheet.sheet) > 0 && found >= 0 && strings.has_prefix(strings.trim_left_space(source[found + len(start):]), "\"\"\""),
		"the style sheet of the web page is not the one of `oracle/expected/rules.json`: make the file again (`oracle/make.mjs`)",
	)
	scope_of :: proc(t: ^testing.T, names: []string) -> (scope: Scope) {
		for name in names {
			found := false
			for known, class in CLASS_NAMES {
				if known == name {
					scope += {class}
					found = true
				}
			}
			testing.expectf(t, found, "the style sheet has the class %s, and `Class` does not", name)
		}
		return scope
	}
	at := 0
	for rule in sheet.rules {
		if !testing.expectf(t, at < len(RULES), "the style sheet has more rules than the table: %v", rule) {
			return
		}
		ours := RULES[at]
		at += 1
		testing.expectf(t, ours.own == scope_of(t, rule.own) && ours.above == scope_of(t, rule.above), "rule %d is for %v inside %v", at, rule.own, rule.above)
		testing.expectf(t, ours.colored == (rule.role >= 0) && (rule.role < 0 || int(ours.role) == rule.role), "rule %d (%v) has the role %d", at, rule.own, rule.role)
		testing.expectf(t, int(transmute(u8)ours.flags) == rule.flags, "rule %d (%v) has the flags %d", at, rule.own, rule.flags)
	}
	testing.expect_value(t, at, len(RULES))
	// What the emitter keeps styles by (`ABOVE_CLASSES`).
	asked: Scope
	for rule in RULES {
		testing.expectf(t, card(rule.above) <= 1, "the rule for %v asks for more than one class around it", rule.own)
		asked += rule.above
	}
	testing.expect_value(t, asked, ABOVE_CLASSES)
}

// What the rules give, one line for each kind of rule.
@(test)
test_the_style_of_a_scope :: proc(t: ^testing.T) {
	style_of :: proc(scopes: ..Scope) -> Style {
		stack := make([dynamic]Level, context.temp_allocator)
		style: Style
		for scope in scopes {
			style = style_under(stack[:], style, scope)
			inside := scope
			if len(stack) > 0 {
				inside += stack[len(stack) - 1].inside
			}
			append(&stack, Level{classes = scope, inside = inside, style = style})
		}
		return style
	}
	defer free_all(context.temp_allocator)
	// A scope with a rule has the role of the rule.
	testing.expect_value(t, style_of({.Keyword}), Style{role = .Keyword})
	testing.expect_value(t, style_of({.Literal}), Style{role = .Keyword})
	testing.expect_value(t, style_of({.Attr}), Style{role = .Attribute})
	// A scope with no rule has the role of the scope around it.
	testing.expect_value(t, style_of({.Function}), Style{})
	testing.expect_value(t, style_of({.String}, {.Function}), Style{role = .String})
	// The innermost scope with a rule wins.
	testing.expect_value(t, style_of({.Comment}, {.Doctag}), Style{role = .Doc_Keyword})
	// Code in a string is plain again.
	testing.expect_value(t, style_of({.String}, {.Subst}), Style{role = .Plain})
	testing.expect_value(t, style_of({.String}, {.Subst}, {.Number}), Style{role = .Number})
	// A rule with more classes wins over one with fewer: the name of a
	// class is a declaration, each other title a function.
	testing.expect_value(t, style_of({.Title}), Style{role = .Function})
	testing.expect_value(t, style_of({.Title, .Function_}), Style{role = .Function})
	testing.expect_value(t, style_of({.Title, .Class_}), Style{role = .Declaration})
	testing.expect_value(t, style_of({.Title, .Class_, .Inherited__}), Style{role = .Declaration})
	testing.expect_value(t, style_of({.Variable}), Style{role = .Variable})
	testing.expect_value(t, style_of({.Variable, .Language_}), Style{role = .Keyword})
	// A rule for a scope inside another: a keyword in a preprocessor line
	// keeps the color of the line, and a string in it is a string.
	testing.expect_value(t, style_of({.Meta}, {.Keyword}), Style{role = .Preprocessor})
	testing.expect_value(t, style_of({.Meta}, {.Function}, {.Keyword}), Style{role = .Preprocessor})
	testing.expect_value(t, style_of({.Meta}, {.String}), Style{role = .String})
	// The flags go down to the scopes inside, and the roles do not mix.
	testing.expect_value(t, style_of({.Emphasis}), Style{flags = {.Italic}})
	testing.expect_value(t, style_of({.Strong}, {.Emphasis}, {.Keyword}), Style{role = .Keyword, flags = {.Italic, .Bold}})
	testing.expect_value(t, style_of({.Addition}), Style{role = .Variable, flags = {.Added}})
	testing.expect_value(t, style_of({.Deletion}, {.String}), Style{role = .String, flags = {.Deleted}})
}

// Each name of a grammar is a name of `COLORS.languages` and gives the
// runs of that grammar, in any case of letters, and no two grammars have
// the same name; a name that is not there gives no run.
@(test)
test_the_names_of_the_languages :: proc(t: ^testing.T) {
	made := make([dynamic]extension.Run)
	defer delete(made)
	defer free_all(context.temp_allocator)
	at := 0
	for &g in grammars {
		for name in g.names {
			if testing.expectf(t, at < len(COLORS.languages), "%s is not in the list of languages", name) {
				testing.expect_value(t, COLORS.languages[at], name)
			}
			at += 1
			testing.expectf(t, grammar_of(name) == &g, "%s is a name of two grammars", name)
			clear(&made)
			// A text with something that each language colors.
			COLORS.runs(strings.to_upper(name, context.temp_allocator), "\"x\"\nx = \"x\"\n<!-- x -->\n# x\n+x\n>>> 1\n", &made)
			testing.expectf(t, (len(made) == 0) == (g.build == plaintext), "%s gives %d runs", name, len(made))
		}
	}
	testing.expect_value(t, len(COLORS.languages), at)
	clear(&made)
	COLORS.runs("no-such-language", "1 true \"x\"", &made)
	COLORS.runs("", "1", &made)
	testing.expect_value(t, len(made), 0)
	// The runs are appended: what the list had stays.
	COLORS.runs("json", "1", &made)
	COLORS.runs("json", "[true]", &made)
	testing.expect_value(t, len(made), 2)
	testing.expect_value(t, made[1], extension.Run{start = 1, end = 5, role = .Keyword})
}

// Two threads color texts at the same time, and each has the runs that
// one thread alone has: a call keeps no state.
@(test)
test_two_threads_at_a_time :: proc(t: ^testing.T) {
	Work :: struct {
		source: string,
		alone:  []extension.Run,
		same:   bool,
	}
	sources := [2]string{`{"a": [1, 2.5e3, true, null], "b": "x\"y" /* c */}`, `[{"k":"v"}, // TODO: more
 -1, 'q', false]`}
	works: [2]Work
	threads: [2]^thread.Thread
	for &w, i in works {
		made := make([dynamic]extension.Run)
		runs("json", sources[i], &made)
		w = {source = sources[i], alone = made[:], same = true}
	}
	defer for w in works {
		delete(w.alone)
	}
	for &w, i in works {
		threads[i] = thread.create_and_start_with_poly_data(&w, proc(w: ^Work) {
			made := make([dynamic]extension.Run)
			defer delete(made)
			for _ in 0 ..< 2000 {
				clear(&made)
				runs("json", w.source, &made)
				if len(made) != len(w.alone) {
					w.same = false
					continue
				}
				for run, i in made {
					w.same &&= run == w.alone[i]
				}
				free_all(context.temp_allocator)
			}
		}, context)
	}
	for th in threads {
		thread.join(th)
		thread.destroy(th)
	}
	testing.expect(t, works[0].same && works[1].same)
	testing.expect(t, len(works[0].alone) > 5 && len(works[1].alone) > 5)
}

// A text that is made to cost much does not hang: a long line of one
// piece of text again and again, which starts a rule at each place, or
// which a rule reads to its end from each place (a word of 1 MB, a
// comment of 1 MB of spaces). The engine stops at its limit of work when
// the work grows with the square of the length (the upstream has no
// limit, and does hang on some of these).
@(test)
test_a_hard_text_does_not_hang :: proc(t: ^testing.T) {
	thread_time :: proc() -> time.Duration {
		now: posix.timespec
		posix.clock_gettime(.THREAD_CPUTIME_ID, &now)
		return time.Duration(now.tv_sec) * time.Second + time.Duration(now.tv_nsec)
	}
	// The languages are tried at the same time, each in a thread with
	// its own memory, which says what went wrong.
	Trial :: struct {
		language: string,
		slow:     string,
		slowest:  time.Duration,
		in_order: bool,
	}
	languages := expected_languages()
	trials := make([]Trial, len(languages))
	threads := make([]^thread.Thread, len(languages))
	defer delete(languages)
	defer delete(trials)
	defer delete(threads)
	for entry, i in languages {
		trials[i] = {language = entry.language, in_order = true}
		threads[i] = thread.create_and_start_with_poly_data(&trials[i], proc(trial: ^Trial) {
			made := make([dynamic]extension.Run)
			defer delete(made)
			g := grammar_of(trial.language)
			for piece in ([?]string{"\"", "[", "'", "\\", "1e", " ", "$", "${", "(", "<<", "/", "a.", "<A", "#\"", "`", "*", "](", "<a>", "x:", "\n", "= (", "-"}) {
				for head in ([?]string{"", "// ", "\""}) {
					source := strings.concatenate({head, strings.repeat(piece, (1 << 20) / len(piece), context.temp_allocator)}, context.temp_allocator)
					clear(&made)
					start := thread_time()
					highlight(language_of(g), source, &made, g.options)
					took := thread_time() - start
					if took > trial.slowest {
						trial.slowest = took
						trial.slow = piece
					}
					for run, i in made {
						if !(run.start < run.end && int(run.end) <= len(source) && (i == 0 || made[i - 1].end <= run.start)) {
							trial.in_order = false
							break
						}
					}
					free_all(context.temp_allocator)
				}
			}
		})
	}
	for th, i in threads {
		thread.join(th)
		thread.destroy(th)
		trial := trials[i]
		// The time of the processor in this thread, not of the clock: the
		// threads share the processors, and a computer can sleep. A text
		// needs under a second with no debug information.
		testing.expectf(t, trial.slowest < 20 * time.Second, "%s: 1 MB of %q took %v", trial.language, trial.slow, trial.slowest)
		testing.expectf(t, trial.in_order, "%s: the runs of a hard text are not in order", trial.language)
	}
}

// A matcher that reads ahead from each place of a run reads the run one
// time: a regular expression with number signs that is a line of number
// signs, and a value that is a line of signs before a number. The work
// stays below the limit, so the text has its colors.
//
// The same for a word that is tried at each place of a line of the word
// with nothing between and that read the rest of the line as its name
// ("classclass"), for a pattern of keywords that read the rest of a word
// from each "_" of it (the engine tries it at each place of a text with
// no rule in it), and for a line of the starts of links with no end,
// which each bracket went through. And for the starts of raw strings
// with no end, for digits with "'" between and no suffix after them, and
// for a path of names of classes with no ".new" after it.
@(test)
test_a_run_is_read_one_time :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	made := make([dynamic]extension.Run)
	defer delete(made)
	// A line of one piece, and a number or a heading after it, so that
	// the text has a run.
	line :: proc(piece: string, bytes: int, last: string) -> string {
		return strings.concatenate({strings.repeat(piece, bytes / len(piece), context.temp_allocator), last}, context.temp_allocator)
	}
	sources := [?][2]string {
		{"swift", strings.concatenate({"#/", strings.repeat("#", 200000, context.temp_allocator), "/#"}, context.temp_allocator)},
		{"ini", strings.concatenate({"k = ", strings.repeat("+", 200000, context.temp_allocator), "1"}, context.temp_allocator)},
		{"python", line("_1", 200000, " 1")},
		{"python", line("__1_1", 200000, " 1")},
		{"javascript", line("class", 200000, " 1")},
		{"javascript", line("let", 200000, " 1")},
		{"javascript", line("function", 200000, " 1")},
		{"javascript", line("get", 200000, " 1")},
		{"typescript", line("const", 200000, " 1")},
		{"markdown", line("[x](", 200000, "\n# a")},
		{"markdown", line("[", 200000, "](a\n# a")},
		{"rust", line("fn", 200000, " 1")},
		{"rust", line("for", 200000, " 1")},
		{"rust", line("r#\"", 200000, " 1")},
		{"c", line("1'''", 200000, " 1")},
		{"ruby", line("Aa::", 200000, " 1")},
	}
	for entry in sources {
		g := grammar_of(entry[0])
		clear(&made)
		start := time.tick_now()
		work := highlight(language_of(g), entry[1], &made, g.options)
		testing.expectf(t, time.tick_since(start) < 5 * time.Second, "%s: the text took %v", entry[0], time.tick_since(start))
		testing.expectf(t, work <= len(entry[1]) * WORK_FOR_A_BYTE + WORK_AT_LEAST, "%s: the work is %d for %d bytes", entry[0], work, len(entry[1]))
		testing.expectf(t, len(made) > 0, "%s: no run", entry[0])
	}
}

// Past the limit of work the engine stops: the runs so far stay, in
// order, and the rest of the text is plain. The grammar is one of the
// test: a digit is a number, and a rule that reads from each place to the
// end of the text and finds nothing, so that the work grows with the
// square of the length.
@(test)
test_the_limit_of_work :: proc(t: ^testing.T) {
	arena: virtual.Arena
	if !testing.expect(t, virtual.arena_init_growing(&arena) == nil) {
		return
	}
	defer virtual.arena_destroy(&arena)
	defer free_all(context.temp_allocator)
	language: ^Language
	{
		context.allocator = virtual.arena_allocator(&arena)
		reads_far :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
			m.work += len(text) - at
			return at, false
		}
		shared := common()
		language = compile_language(mode({contains = list(mode({begin = {match = reads_far, first = ANY}}), shared.NUMBER_MODE)}))
	}
	made := make([dynamic]extension.Run)
	defer delete(made)

	// A short text is below the limit: each digit has its run.
	short := strings.repeat("1 ", 100, context.temp_allocator)
	work := highlight(language, short, &made)
	testing.expect(t, work <= len(short) * WORK_FOR_A_BYTE + WORK_AT_LEAST)
	testing.expect_value(t, len(made), 100)

	// A long one is not: the runs stop at the limit.
	clear(&made)
	long := strings.repeat("1 ", 50000, context.temp_allocator)
	work = highlight(language, long, &made)
	testing.expect(t, work > len(long) * WORK_FOR_A_BYTE + WORK_AT_LEAST)
	testing.expect(t, len(made) > 10 && len(made) < 50000)
	for run, i in made {
		testing.expect(t, run.start < run.end && run.role == .Number && (i == 0 || made[i - 1].end < run.start))
	}

	// A mode that starts with no text and has itself in it starts again
	// and again at one place, and each try is a match: the limit stops it.
	{
		context.allocator = virtual.arena_allocator(&arena)
		here :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
			return at, true
		}
		language = compile_language(mode({contains = list(mode({begin = {match = here, first = ANY}, flags = {.Return_Begin}, contains = list(SELF)}))}))
	}
	clear(&made)
	work = highlight(language, "x", &made)
	testing.expect(t, work > WORK_AT_LEAST && work < 2 * WORK_AT_LEAST)
	testing.expect_value(t, len(made), 0)
}
