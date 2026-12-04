// The syntax colors of code blocks: the runs of color roles of the text
// of a code block in a language, the same as the web page of the app
// shows them. The web page colors code with a highlighter that is a
// script; this package is a port of that highlighter (see `UPSTREAM` and
// `LICENSE`): its engine one time (`engine.odin`, `compiler.odin`,
// `modes.odin`, `emitter.odin`), and each grammar as a file of its own
// with the name of the file of the upstream (`json.odin`, `xml.odin`;
// what some grammars share is in `ecmascript.odin`, `css_shared.odin`,
// `c_shared.odin`, `lib_java.odin` and `kws_swift.odin`), with each
// regular expression of a grammar as a
// procedure (`regex.odin`; the classes of Unicode characters that some
// expressions name are in `classes.odin`). A grammar can have text of
// another one in it (a style sheet in a page, a page in a script). The
// colors of the scopes are the rules of the style sheet of the web page
// (`theme.odin`), and the options of a shell command are marked as the
// app marks them (`shell_options.odin`).
//
// The expected runs of each language are in `oracle/expected`, made by
// the highlighter of the web page itself (`oracle/make.mjs`); the tests
// compare all of them, and `oracle/fuzz.mjs` compares random texts.
//
// A grammar is built and compiled one time, at the first text of its
// language, in memory of its own that stays for the life of the process.
// After that it is only read, so two threads can color text at a time.
package syntax

import "../../src/extension"
import "base:runtime"
import "core:mem/virtual"
import "core:sync"

// `languages` is each name of `grammars`, and `main` the first name of
// each with the other names that a list offers (`Grammar.offered`),
// which `list_languages` sets when the program starts.
COLORS := extension.Colors {
	name = "syntax",
	runs = runs,
}

@(init, private)
list_languages :: proc "contextless" () {
	context = runtime.default_context()
	names := make([dynamic]string)
	main := make([dynamic]string, 0, len(grammars))
	for g in grammars {
		append(&names, ..g.names)
		append(&main, g.names[0])
		append(&main, ..g.offered)
	}
	COLORS.languages = names[:]
	COLORS.main = main[:]
}

// A language: its names, and the procedure that builds its grammar.
@(private)
Grammar :: struct {
	// The name of the language, and its other names, in small letters.
	names:    []string,
	build:    proc(shared: ^Common) -> ^Mode,
	// The app marks the options of a shell command in this language.
	options:  bool,
	// Other names of `names` that a list of a host offers as languages
	// of their own: a reader looks for "html", and not for the "xml"
	// whose grammar colors it.
	offered:  []string,
	once:     sync.Once,
	arena:    virtual.Arena,
	language: ^Language,
}

@(private)
grammars := [?]Grammar {
	{names = {"json", "jsonc", "json5"}, build = json},
	// "sh" and "zsh" are names of the grammar. The app colors "shell" and
	// "console" with it too (`CodeFenceInfo.highlightLanguage`), and marks
	// the options of a command in all of them.
	{names = {"bash", "sh", "zsh", "shell", "console"}, build = bash, options = true, offered = {"shell"}},
	{names = {"swift"}, build = swift},
	{names = {"plaintext", "text", "txt"}, build = plaintext},
	{names = {"ini", "toml"}, build = ini, offered = {"toml"}},
	{names = {"sql"}, build = sql},
	{names = {"css"}, build = css},
	{names = {"graphql", "gql"}, build = graphql},
	{names = {"xml", "html", "xhtml", "rss", "atom", "xjb", "xsd", "xsl", "plist", "wsf", "svg"}, build = xml, offered = {"html"}},
	{names = {"javascript", "js", "jsx", "mjs", "cjs"}, build = javascript, offered = {"jsx"}},
	{names = {"typescript", "ts", "tsx", "mts", "cts"}, build = typescript, offered = {"tsx"}},
	{names = {"markdown", "md", "mkdown", "mkd"}, build = markdown},
	{names = {"python", "py", "gyp", "ipython"}, build = python},
	{names = {"python-repl", "pycon"}, build = python_repl},
	// The upstream names this grammar "shell" and "console" too; the app
	// gives those two names to Bash (above), so only this name is left.
	{names = {"shellsession"}, build = shell},
	{names = {"diff", "patch"}, build = diff},
	{names = {"makefile", "mk", "mak", "make"}, build = makefile},
	{names = {"lua", "pluto"}, build = lua},
	{names = {"rust", "rs"}, build = rust},
	{names = {"php"}, build = php},
	{names = {"php-template"}, build = php_template},
	{names = {"r"}, build = r},
	{names = {"c", "h"}, build = c_grammar},
	{names = {"cpp", "cc", "c++", "h++", "hpp", "hh", "hxx", "cxx"}, build = cpp},
	{names = {"objectivec", "mm", "objc", "obj-c", "obj-c++", "objective-c++"}, build = objectivec},
	{names = {"java", "jsp"}, build = java},
	{names = {"kotlin", "kt", "kts", "ktm", "ktx"}, build = kotlin},
	{names = {"csharp", "cs", "c#"}, build = csharp},
	{names = {"ruby", "rb", "gemspec", "podspec", "thor", "irb"}, build = ruby},
	{names = {"yaml", "yml"}, build = yaml},
	{names = {"perl", "pl", "pm"}, build = perl},
	{names = {"go", "golang"}, build = go},
	{names = {"less"}, build = less},
	{names = {"scss"}, build = scss},
	{names = {"vbnet", "vb"}, build = vbnet},
	{names = {"wasm"}, build = wasm},
	{names = {"terraform", "tf", "hcl"}, build = terraform},
}

// The grammar of a name of a language, in small letters; nil for none.
@(private)
grammar_of :: proc(name: string) -> ^Grammar {
	for &g in grammars {
		for known in g.names {
			if known == name {
				return &g
			}
		}
	}
	return nil
}

// The compiled grammar of a language. The first call builds it.
@(private)
language_of :: proc(g: ^Grammar) -> ^Language {
	sync.once_do_with_data(&g.once, proc(data: rawptr) {
			g := (^Grammar)(data)
			if virtual.arena_init_growing(&g.arena) != nil {
				return
			}
			context.allocator = virtual.arena_allocator(&g.arena)
			g.language = compile_language(g.build(common()))
		}, g)
	return g.language
}

// Appends the runs of a text in a language (`extension.Colors.runs`). A
// language that the package does not know gives no run.
runs :: proc(language, source: string, runs: ^[dynamic]extension.Run) {
	if len(language) > 32 || len(source) == 0 || len(source) > int(max(u32)) {
		return
	}
	lower: [32]u8
	for i in 0 ..< len(language) {
		c := language[i]
		lower[i] = c >= 'A' && c <= 'Z' ? c + 32 : c
	}
	g := grammar_of(string(lower[:len(language)]))
	if g == nil {
		return
	}
	compiled := language_of(g)
	if compiled == nil {
		return
	}
	highlight(compiled, source, runs, g.options)
}
