// Expected values come from the upstream TypeScript (src/util/yaml.ts), run with Node on the
// same inputs. Generated; to add a case, run the upstream function on it and copy the result.
package diagram_shared

import "core:strings"
import "core:testing"

@(private = "file")
YAML_CASES := [?]struct {
	source: string,
	expected: string,
} {
	{"{\n shape: rounded \n}", "{\"shape\":\"rounded\"}"},
	{"{\nshape: rounded , label: \"DD\"\n}", "{\"shape\":\"rounded\",\"label\":\"DD\"}"},
	{"{\n label: \"This is }\", other: \"clock\"\n}", "{\"label\":\"This is }\",\"other\":\"clock\"}"},
	{"{\n animate: true, animation: fast, w: 100, h: 50.5, x: null, y: ~\n}", "{\"animate\":true,\"animation\":\"fast\",\"w\":n:100,\"h\":n:50.5,\"x\":null,\"y\":null}"},
	{"{\n label: 'single quoted', icon: \"fa:fa-user\", form: circle, pos: t \n}", "{\"label\":\"single quoted\",\"icon\":\"fa:fa-user\",\"form\":\"circle\",\"pos\":\"t\"}"},
	{"{\n a: [1, 2, three], b: {c: d, e: [f]}\n}", "{\"a\":[n:1,n:2,\"three\"],\"b\":{\"c\":\"d\",\"e\":[\"f\"]}}"},
	{"{\n}", "{}"},
	{"\n        shape: circle\n        other: \"clock\"\n     \n", "{\"shape\":\"circle\",\"other\":\"clock\"}"},
	{"\n        label: |\n          This is a\n          multiline string\n        other: \"clock\"\n     \n", "{\"label\":\"This is a\\nmultiline string\\n\",\"other\":\"clock\"}"},
	{"\n        label: >\n          folded\n          text\n\n          second paragraph\n        other: 1\n", "{\"label\":\"folded text\\nsecond paragraph\\n\",\"other\":n:1}"},
	{"\n        label: \"This is a<br/>multiline string\"\n        other: \"clock\"\n", "{\"label\":\"This is a<br/>multiline string\",\"other\":\"clock\"}"},
	{"title: Hello world\nconfig:\n  theme: dark\n  flowchart:\n    curve: linear\n    htmlLabels: false\n", "{\"title\":\"Hello world\",\"config\":{\"theme\":\"dark\",\"flowchart\":{\"curve\":\"linear\",\"htmlLabels\":false}}}"},
	{"title: \"Quoted: title\"\ndisplayMode: compact\n", "{\"title\":\"Quoted: title\",\"displayMode\":\"compact\"}"},
	{"config:\n  themeVariables:\n    primaryColor: \"#ff0000\"\n    fontSize: 16px\n  look: handDrawn # trailing comment\n", "{\"config\":{\"themeVariables\":{\"primaryColor\":\"#ff0000\",\"fontSize\":\"16px\"},\"look\":\"handDrawn\"}}"},
	{"list:\n  - a\n  - b: 1\n    c: 2\n  - [x, y]\nempty:\n", "{\"list\":[\"a\",{\"b\":n:1,\"c\":n:2},[\"x\",\"y\"]],\"empty\":null}"},
	{"a: 0x1f\nb: -12\nc: 1e3\nd: .5\ne: \"12\"\nf: True\ng: FALSE\nh: Null\n", "{\"a\":n:31,\"b\":n:-12,\"c\":n:1000,\"d\":n:0.5,\"e\":\"12\",\"f\":true,\"g\":false,\"h\":null}"},
	{"key with spaces: plain value\nurl: http://example.com/a#b\n", "{\"key with spaces\":\"plain value\",\"url\":\"http://example.com/a#b\"}"},
	{"multi: this is\n  continued on the next line\nnext: 1\n", "{\"multi\":\"this is continued on the next line\",\"next\":n:1}"},
	{"# only a comment\n", "null"},
	{"", "null"},
	{"just a scalar", "\"just a scalar\""},
	{"- 1\n- 2\n", "[n:1,n:2]"},
	{"a: {\n  b: 1,\n  c: [2,\n    3]\n}\nd: \"two\n  lines\"\ne: 5\n", "{\"a\":{\"b\":n:1,\"c\":[n:2,n:3]},\"d\":\"two lines\",\"e\":n:5}"},
	{"{\n a: 1, # comment\n b: 2\n}", "{\"a\":n:1,\"b\":n:2}"},
	{"__proto__: 1\nb:\n  __proto__: {x: 1}\n", "{\"__proto__\":n:1,\"b\":{\"__proto__\":{\"x\":n:1}}}"},
	{"{ __proto__: { polluted: true } }", "{\"__proto__\":{\"polluted\":true}}"},
	{"{ a: [[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[ }", "ERR : YAML: nesting is too deep"},
	{"a: {\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n b: 1,\n", "ERR : YAML: unexpected end of the stream within a flow collection"},
	{"{ a: 1", "ERR : YAML: unexpected end of the stream within a flow collection"},
	{"\"a\\x41\\u00e9\\U0001F600 \\ud83d\\ude00 \\t\\N\\_\\L\"", "\"aA\u00e9\U0001f600 \U0001f600 \\t\u0085\u00a0\u2028\""},
	{"s: \"bad \\q\"\n", "ERR : YAML: unknown escape sequence"},
	{"s: \"\\xZZ\"\n", "ERR : Invalid code point NaN"},
	{"s: \"\\U00110000\"\n", "ERR : Invalid code point 1114112"},
	{"s: \"\\u -1\"\n", "ERR : Invalid code point -1"},
	{"a: 'it''s'\nb: \"multi\n  line\"\n", "{\"a\":\"it's\",\"b\":\"multi line\"}"},
	{"key: |+\n  keep\n\n\nnext: 1\n", "{\"key\":\"keep\\n\\n\\n\",\"next\":n:1}"},
	{"key: >-\n  a\n  b\n\n  c\n   d\n  e\n", "{\"key\":\"a b\\nc\\n d\\ne\"}"},
	{"key: |2\n    indented\n   less\n", "{\"key\":\"  indented\\n less\\n\"}"},
	{"key: |\n\n\n", "{\"key\":\"\"}"},
	{"key: >+\n  x\n\n", "{\"key\":\"x\\n\\n\\n\"}"},
	{"a:\n\tb: 1\n", "ERR : YAML: tabs are not allowed for indentation"},
	{"a: 1\n b: 2\n", "{\"a\":\"1 b: 2\"}"},
	{"a:\n  b: 1\n c: 2\n", "ERR : YAML: bad indentation of a mapping entry"},
	{"- a\n- - b\n  - c\n- d: 1\n  e: [1, {f: g}]\n-\n  - h\n- # c\n  i\n", "[\"a\",\"- b - c\",{\"d\":n:1,\"e\":[n:1,{\"f\":\"g\"}]},[\"h\"],\"i\"]"},
	{"1: one\n0: zero\nb: x\n10: ten\n01: lead\n4294967295: big\n", "{\"0\":\"zero\",\"1\":\"lead\",\"10\":\"ten\",\"b\":\"x\",\"4294967295\":\"big\"}"},
	{"{ a: 1, a: 2, 3: c }", "{\"3\":\"c\",\"a\":n:2}"},
	{"a: .inf\nb: -.Inf\nc: .nan\nd: 0o17\ne: 0b101\nf: +12\ng: 1.\nh: 0x\ni: -0x10\nj: +.INF\nk: 01\nl: 1e400\nm: -0\nn: 0X1F\n", "{\"a\":n:Infinity,\"b\":n:-Infinity,\"c\":n:NaN,\"d\":n:15,\"e\":n:5,\"f\":n:12,\"g\":n:1,\"h\":\"0x\",\"i\":n:-16,\"j\":n:Infinity,\"k\":n:1,\"l\":n:Infinity,\"m\":n:0,\"n\":\"0X1F\"}"},
	{"x: 9007199254740993\ny: 0x1fffffffffffff1\nz: 0x20000000000001\nw: 0b111111111111111111111111111111111111111111111111111111111111\n", "{\"x\":n:9007199254740992,\"y\":n:144115188075855860,\"z\":n:9007199254740992,\"w\":n:1152921504606847000}"},
	{"{ a: [1, 2 }", "ERR : YAML: unexpected end of the stream within a flow collection"},
	{"{ a: 1 } trailing", "ERR : YAML: unexpected content after a value"},
	{"a: [1, 2,\n  3]\n", "{\"a\":[n:1,n:2,n:3]}"},
	{"a: \"\\\n  continued\"\n", "{\"a\":\"continued\"}"},
	{"'quoted key': 1\n\"dq\\tkey\": 2\n'it''s': 3\n", "{\"quoted key\":n:1,\"dq\\tkey\":n:2,\"it's\":n:3}"},
	{"a: b: c\n", "{\"a\":\"b: c\"}"},
	{"---\na: 1\n...\n", "ERR : YAML: can not read a block mapping entry"},
	{"a: 1\n---\nb: 2\n", "{\"a\":n:1,\"b\":n:2}"},
	{"url: http://x.com:8080/a\n", "{\"url\":\"http://x.com:8080/a\"}"},
	{"a: 'unterminated\n", "ERR : YAML: unexpected end of the stream within a single quoted scalar"},
	{"a: \"unterminated\n  still\n", "ERR : YAML: unexpected end of the stream within a double quoted scalar"},
	{"a: \u3000b\n", "{\"a\":\"b\"}"},
	{"s: \"\u65e5\u672c\u8a9e\\u3000x\"\n", "{\"s\":\"\u65e5\u672c\u8a9e\u3000x\"}"},
	{"a: #comment\n  b: 1\n", "{\"a\":{\"b\":n:1}}"},
	{"a: [1,, 2]", "ERR : YAML: expected the node content, but found ','"},
	{"a: [1 2]", "{\"a\":[\"1 2\"]}"},
	{"a: null\nb: ~\nc:\nd: 'null'\ne: NULL\n", "{\"a\":null,\"b\":null,\"c\":null,\"d\":\"null\",\"e\":null}"},
	{"a: -\nb: - x\n", "{\"a\":\"-\",\"b\":\"- x\"}"},
	{"\u00e9moji: \U0001f600 ok\nkey\U0001f600: v\n", "{\"\u00e9moji\":\"\U0001f600 ok\",\"key\U0001f600\":\"v\"}"},
	{"a: { b: [ {c: 1}, {d: [2, 3]} ], e: \"x\" }\n", "{\"a\":{\"b\":[{\"c\":n:1},{\"d\":[n:2,n:3]}],\"e\":\"x\"}}"},
	{"a: [a: b]\n", "{\"a\":[\"a: b\"]}"},
	{"[1, [2, [3]], {a: b}]", "[n:1,[n:2,[n:3]],{\"a\":\"b\"}]"},
	{"a: |\n  line1\n    deeper\n  line3\n", "{\"a\":\"line1\\n  deeper\\nline3\\n\"}"},
	{"a: >\n  one\n  two\n\n\n  three\n", "{\"a\":\"one two\\n\\nthree\\n\"}"},
	{"p: plain # c\n  more\n", "{\"p\":\"plain more\"}"},
	{"a: x\n\n\n  y\n", "{\"a\":\"x\\n\\ny\"}"},
	{"k: v\n# comment\n  # indented comment\nk2: v2\n", "{\"k\":\"v\",\"k2\":\"v2\"}"},
	{"- x\n  - y\n", "[\"x - y\"]"},
	{": no key\n", "\": no key\""},
	{"-1: neg\n", "{\"-1\":\"neg\"}"},
	{"true: yes\nnull: n\n~: t\n1.50: f\n0x10: h\n", "{\"16\":\"h\",\"true\":\"yes\",\"null\":\"t\",\"1.5\":\"f\"}"},
	{"\"a\\\"b\": 1\n", "{\"a\\\"b\":n:1}"},
	{"'a''b': 1\n", "{\"a'b\":n:1}"},
	{"\"key\" : v\n", "{\"key\":\"v\"}"},
	{"{\"a\": 1, \"b\": \"x\"}", "{\"a\":n:1,\"b\":\"x\"}"},
	{"a: \"x\" # ok\nb: \"y\" z\n", "ERR : YAML: unexpected content after a value"},
	{"seq:\n- a\n- b\nnext: 1\n", "{\"seq\":[\"a\",\"b\"],\"next\":n:1}"},
	{"a: [\n  1,\n  2\n]\nb: 3\n", "{\"a\":[n:1,n:2],\"b\":n:3}"},
	{"a: 'multi\n\n  line'\n", "{\"a\":\"multi\\nline\"}"},
	{"a: \"tab\\there\"\n", "{\"a\":\"tab\\there\"}"},
	{"a:    \n  - 1\n", "{\"a\":[n:1]}"},
	{"a: |-\n  x\n\n", "{\"a\":\"x\"}"},
	{"a: >2\n   x\n  y\n", "{\"a\":\" x\\ny\\n\"}"},
	{"a: 1 # c\nb: 2#notcomment\n", "{\"a\":n:1,\"b\":\"2#notcomment\"}"},
}

@(test)
test_yaml :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for c in YAML_CASES {
		got: string
		value, err := parse_yaml(c.source)
		if err != nil {
			got = strings.concatenate({"ERR : ", err.message})
		} else {
			got = dump_value(value)
		}
		testing.expectf(t, got == c.expected, "%q\n  got  %s\n  want %s", c.source, got, c.expected)
	}
	free_all(context.temp_allocator)
}
