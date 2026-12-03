// The grammar of Bash: a port of `src/languages/bash.js` of the upstream.
package syntax

@(private = "file")
SH_LIKE_SHELLS := [?]string {
	"fish", "bash", "zsh", "sh", "csh", "ksh", "tcsh", "dash", "scsh",
}

@(private = "file")
KEYWORDS := [?]string {
	"if", "then", "else", "elif", "fi", "time", "for", "while", "until", "in", "do", "done", "case",
	"esac", "coproc", "function", "select",
}

@(private = "file")
LITERALS := [?]string {
	"true", "false",
}

// http://www.gnu.org/software/bash/manual/html_node/Shell-Builtin-Commands.html
@(private = "file")
SHELL_BUILT_INS := [?]string {
	"break", "cd", "continue", "eval", "exec", "exit", "export", "getopts", "hash", "pwd", "readonly",
	"return", "shift", "test", "times", "trap", "umask", "unset",
}

@(private = "file")
BASH_BUILT_INS := [?]string {
	"alias", "bind", "builtin", "caller", "command", "declare", "echo", "enable", "help", "let",
	"local", "logout", "mapfile", "printf", "read", "readarray", "source", "sudo", "type", "typeset",
	"ulimit", "unalias",
}

@(private = "file")
ZSH_BUILT_INS := [?]string {
	"autoload", "bg", "bindkey", "bye", "cap", "chdir", "clone", "comparguments", "compcall",
	"compctl", "compdescribe", "compfiles", "compgroups", "compquote", "comptags", "comptry",
	"compvalues", "dirs", "disable", "disown", "echotc", "echoti", "emulate", "fc", "fg", "float",
	"functions", "getcap", "getln", "history", "integer", "jobs", "kill", "limit", "log", "noglob",
	"popd", "print", "pushd", "pushln", "rehash", "sched", "setcap", "setopt", "stat", "suspend",
	"ttyctl", "unfunction", "unhash", "unlimit", "unsetopt", "vared", "wait", "whence", "where",
	"which", "zcompile", "zformat", "zftp", "zle", "zmodload", "zparseopts", "zprof", "zpty",
	"zregexparse", "zsocket", "zstyle", "ztcp",
}

@(private = "file")
GNU_CORE_UTILS := [?]string {
	"chcon", "chgrp", "chown", "chmod", "cp", "dd", "df", "dir", "dircolors", "ln", "ls", "mkdir",
	"mkfifo", "mknod", "mktemp", "mv", "realpath", "rm", "rmdir", "shred", "sync", "touch",
	"truncate", "vdir", "b2sum", "base32", "base64", "cat", "cksum", "comm", "csplit", "cut",
	"expand", "fmt", "fold", "head", "join", "md5sum", "nl", "numfmt", "od", "paste", "ptx", "pr",
	"sha1sum", "sha224sum", "sha256sum", "sha384sum", "sha512sum", "shuf", "sort", "split", "sum",
	"tac", "tail", "tr", "tsort", "unexpand", "uniq", "wc", "arch", "basename", "chroot", "date",
	"dirname", "du", "echo", "env", "expr", "factor", "groups", "hostid", "id", "link", "logname",
	"nice", "nohup", "nproc", "pathchk", "pinky", "printenv", "printf", "pwd", "readlink", "runcon",
	"seq", "sleep", "stat", "stdbuf", "stty", "tee", "test", "timeout", "tty", "uname", "unlink",
	"uptime", "users", "who", "whoami", "yes",
}

// Shell modifiers
@(private = "file")
SHELL_MODIFIERS := [?]string {
	"set", "shopt",
}

// `\$[\w\d#@][\w\d_]*(?![\w\d])(?![$])`
// A name after a dollar sign. The look ahead tries to keep out what is
// no variable of a shell at all, like `$ident$`. The name takes all its
// characters; with fewer the first look ahead fails, so the second one
// is tried one time.
@(private = "file")
var_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at + 1 >= len(text) || text[at] != '$' {
		return at, false
	}
	c := text[at + 1]
	if !is_word(c) && c != '#' && c != '@' {
		return at, false
	}
	end = word_end(text, at + 2)
	if end < len(text) && text[end] == '$' {
		return at, false
	}
	return end, true
}

// `((^|\s))(#.*$)`, from the list `[/(^|\s)/, /#.*$/]`: a comment starts
// at the start of a line or after white space, and goes to the end of the
// line. Piece 1 is the white space, piece 2 the comment.
@(private = "file")
comment_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	hash := -1
	if at_line_start(text, at) && at < len(text) && text[at] == '#' {
		hash = at
	} else if n := space_length(text, at); n > 0 && at + n < len(text) && text[at + n] == '#' {
		hash = at + n
	}
	if hash < 0 {
		return at, false
	}
	end = hash + 1
	for {
		n := dot_length(text, end)
		if n == 0 {
			break
		}
		end += n
	}
	m.groups[1] = {at, hash}
	m.groups[2] = {hash, end}
	return end, true
}

// `<<-?\s*(?=\w+)`
@(private = "file")
here_doc_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if !has_at(text, at, "<<") {
		return at, false
	}
	end = at + 2
	if end < len(text) && text[end] == '-' {
		end += 1
	}
	end = skip_spaces(text, end)
	if end >= len(text) || !is_word(text[end]) {
		m.work += end - at
		return at, false
	}
	return end, true
}

// `(\w+)`: the word that ends a here document, and each word in it.
@(private = "file")
word_group :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end, ok = word_run(text, at, m)
	m.groups[1] = ok ? {at, end} : {-1, -1}
	return
}

// `\$?\(\(`
@(private = "file")
arithmetic_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	start := at
	if start < len(text) && text[start] == '$' {
		start += 1
	}
	if has_at(text, start, "((") {
		return start + 2, true
	}
	return at, false
}

// `\d+#[0-9a-f]+`: a number with its base.
@(private = "file")
based_number :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	for end < len(text) && is_digit(text[end]) {
		end += 1
	}
	if end == at || end + 1 >= len(text) || text[end] != '#' {
		m.work += end - at
		return at, false
	}
	digits := end + 1
	end = digits
	for end < len(text) && (is_digit(text[end]) || (text[end] >= 'a' && text[end] <= 'f')) {
		end += 1
	}
	return end, end > digits
}

// `\w[\w\d_]*\s*\(\s*\)\s*\{`: the name of a function, where it is
// declared. The expression has no boundary before the name, so it is
// tried at each character of a word, and the answer is the same for each
// of them: what is after the word. The answer is kept for the word.
@(private = "file")
function_begin :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || !is_word(text[at]) {
		return at, false
	}
	owner := rawptr(function_begin)
	if kept_end, kept_ok, known := memo_get(m, owner, text, at); known {
		return kept_ok ? kept_end : at, kept_ok
	}
	word := word_end(text, at)
	end, ok = after_function_name(text, word)
	memo_set(m, owner, text, at, word, end, ok)
	return ok ? end : at, ok
}

// `\s*\(\s*\)\s*\{`
@(private = "file")
after_function_name :: proc(text: string, at: int) -> (end: int, ok: bool) {
	end = skip_spaces(text, at)
	if end >= len(text) || text[end] != '(' {
		return at, false
	}
	end = skip_spaces(text, end + 1)
	if end >= len(text) || text[end] != ')' {
		return at, false
	}
	end = skip_spaces(text, end + 1)
	if end >= len(text) || text[end] != '{' {
		return at, false
	}
	return end + 1, true
}

// `(\/[a-z._-]+)+`: a path. It has no scope: it takes paths out of the
// way of the keywords.
@(private = "file")
path_match :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	end = at
	for end < len(text) && text[end] == '/' {
		part := end + 1
		for part < len(text) {
			c := text[part]
			if !((c >= 'a' && c <= 'z') || c == '.' || c == '_' || c == '-') {
				break
			}
			part += 1
		}
		if part == end + 1 {
			break
		}
		end = part
	}
	return end, end > at
}

// `\b[a-z][a-z0-9._-]+\b`: what a keyword of a shell can be. The word
// takes all its characters and gives back from its end until a word
// boundary is there.
@(private = "file")
keyword_pattern :: proc(text: string, at: int, m: ^Match) -> (end: int, ok: bool) {
	if at >= len(text) || text[at] < 'a' || text[at] > 'z' || !word_boundary(text, at) {
		return at, false
	}
	end = at + 1
	for end < len(text) {
		c := text[end]
		if !((c >= 'a' && c <= 'z') || is_digit(c) || c == '.' || c == '_' || c == '-') {
			break
		}
		end += 1
	}
	for ; end >= at + 2; end -= 1 {
		if word_boundary(text, end) {
			return end, true
		}
	}
	return at, false
}

bash :: proc(shared: ^Common) -> ^Mode {
	VAR := mode({scope = {.Variable}})
	BRACED_VAR := mode(
		{
			begin = lit("${"),
			end = lit("}"),
			contains = list(
				SELF,
				mode({begin = lit(":-"), contains = list(VAR)}), // default values
			),
		},
	)
	VAR.variants = variants({begin = {match = var_begin, first = set("$")}}, BRACED_VAR^)

	SUBST := mode({scope = {.Subst}, begin = lit("$("), end = lit(")")})
	COMMENT := mode(
		{
			begin = {match = comment_match, first = set("#\\s"), groups = 2},
			begin_scopes = scopes({}, {.Comment}),
			contains = COMMENT(Pattern{}, Pattern{}).contains,
		},
	)
	HERE_DOC := mode(
		{
			begin = {match = here_doc_begin, first = set("<")},
			starts = mode(
				{
					contains = list(
						END_SAME_AS_BEGIN(
							mode(
								{
									begin = {match = word_group, first = set("\\w"), groups = 1},
									end = {match = word_group, first = set("\\w"), groups = 1},
									scope = {.String},
								},
							),
						),
					),
				},
			),
		},
	)
	QUOTE_STRING := mode({scope = {.String}, begin = lit("\""), end = lit("\""), contains = list(shared.BACKSLASH_ESCAPE, VAR, SUBST)})
	SUBST.contains = list(shared.BACKSLASH_ESCAPE, QUOTE_STRING)
	ESCAPED_QUOTE := mode({begin = lit("\\\"")})
	APOS_STRING := mode({scope = {.String}, begin = lit("'"), end = lit("'")})
	ESCAPED_APOS := mode({begin = lit("\\'")})
	ARITHMETIC := mode(
		{
			begin = {match = arithmetic_begin, first = set("$(")},
			end = lit("))"),
			contains = list(mode({begin = {match = based_number, first = set("\\d")}, scope = {.Number}}), shared.NUMBER_MODE, VAR),
		},
	)
	KNOWN_SHEBANG := SHEBANG(SH_LIKE_SHELLS[:])
	FUNCTION := mode(
		{
			scope = {.Function},
			begin = {match = function_begin, first = set("\\w")},
			flags = {.Return_Begin},
			contains = list(mode(inherit(shared.TITLE_MODE^, {begin = {match = word_run, first = set("\\w")}}))),
		},
	)

	// to consume paths to prevent keyword matches inside them
	PATH_MODE := mode({begin = {match = path_match, first = set("/")}})

	return mode(
		{
			keywords = keywords(
				{scope = {.Keyword}, words = KEYWORDS[:]},
				{scope = {.Literal}, words = LITERALS[:]},
				{scope = {.Built_In}, words = SHELL_BUILT_INS[:]},
				{scope = {.Built_In}, words = BASH_BUILT_INS[:]},
				{scope = {.Built_In}, words = SHELL_MODIFIERS[:]},
				{scope = {.Built_In}, words = ZSH_BUILT_INS[:]},
				{scope = {.Built_In}, words = GNU_CORE_UTILS[:]},
				pattern = {match = keyword_pattern, first = set("a-z")},
			),
			contains = list(
				KNOWN_SHEBANG, // to catch known shells and boost relevancy
				SHEBANG(nil), // to catch unknown shells but still highlight the shebang
				FUNCTION,
				ARITHMETIC,
				COMMENT,
				HERE_DOC,
				PATH_MODE,
				QUOTE_STRING,
				ESCAPED_QUOTE,
				APOS_STRING,
				ESCAPED_APOS,
				VAR,
			),
		},
	)
}
