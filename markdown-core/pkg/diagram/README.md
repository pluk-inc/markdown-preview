# Diagram library

A Mermaid renderer in Odin: the text of a diagram in, an SVG out. It is a
port of an MIT TypeScript renderer (`UPSTREAM` has its repository and the
commit that is ported; `LICENSE` is its license, which a port must keep).
The library knows nothing of Markdown or of the core: the core uses it
through the diagram extension.

## Packages

| Folder | Package | Upstream | Uses |
| --- | --- | --- | --- |
| `layout/` | `diagram_layout` | `src/layout/` | nothing |
| `shared/` | `diagram_shared` | `src/*.ts`, `src/util/`, `src/text/`, `src/svg/` | `diagram_layout` |
| `diagrams/common/` | `diagram_common` | `src/diagrams/common/` | `diagram_shared`, `diagram_layout` |
| `diagrams/<type>/` | `diagram_<type>` | `src/diagrams/<type>/` | the ones above |
| `.` | `diagram` | `src/core.ts` and the list of types | all |

The upstream root files, `util/`, `text/` and `svg/` import each other in
a circle, which Odin packages cannot do, so they are one package. A file
keeps its folder in its name there: `src/svg/builder.ts` is
`shared/svg_builder.odin`, `src/text/label.ts` is `shared/text_label.odin`,
`src/errors.ts` is `shared/errors.odin`.

## Types

A type is in `registry.odin` once all of its oracle cases are equal. The
types that are done, with the cases that the tests compare:

| Type | Package | Oracle cases | With options | Models |
| --- | --- | --- | --- | --- |
| flowchart | `diagram_flowchart` | 590 (54 errors) | 38 | 1,400 (104 errors) |
| sequence | `diagram_sequence` | 165 (15 errors) | 35 | 815 (76 errors) |

The other types of the upstream are not ported yet: `render` gives the
error "Diagram type … is not supported yet." for them.

## How the port is written

The aim is the same output for the same input, byte for byte, and a port
that follows the upstream when it changes: a diff of an upstream file
must map to the Odin file of the same name, line for line where it can.

- **One Odin file for each upstream file**, with the declarations in the
  same order and with the same names (procedures in `snake_case`, types
  in `Ada_Case`). The first line of the file names the upstream file.
  The upstream comments come along: they explain quirks that the code
  keeps on purpose.
- **Numbers are `f64`**, as a JavaScript number is. Use an integer only
  where the upstream value is an index or a count. `Math.round` is
  `js_round` (it rounds .5 up, also for a negative number), and a number
  that becomes text goes through `js_number` (the same digits as
  `String(n)`), never through `fmt`. `Math.cos`, `Math.sin`, `Math.acos`
  and `Math.atan2` are `js_cos`, `js_sin`, `js_acos` and `js_atan2`
  (`shared/js_math.odin`, a port of the engine's fdlibm), never
  `core:math`, which gives other bits for some arguments.
- **Text is UTF-8**, and JavaScript text is UTF-16. The upstream never sees
  invalid UTF-8, as its host decodes the text first: the entry (`render`,
  `parse`, `detect_type`, `supports`) does the same with `well_formed`,
  which puts one U+FFFD for each maximal invalid subpart, so the rest of
  the port reads valid UTF-8 only. Where the upstream
  reads `length`, `charCodeAt`, an index or a `slice` of text that can
  hold more than ASCII, the result depends on UTF-16 units: use the
  helpers of `shared/js.odin` (`utf16_len`, `utf16_units`) so the result
  is the same. ASCII-only text (keywords, numbers) can use bytes.
- **A lone surrogate.** An escape in valid source (`"\uD800"` in YAML or
  JSON) gives JavaScript text half of a pair. The port keeps it as WTF-8
  does (the bytes ED A0 80 to ED BF BF), so that it is measured and
  dropped as the upstream does. `for r in text` reads those three bytes as
  three U+FFFD: where the code point matters, read with `decode_at`,
  `rune_at` or `next_rune`. `esc` drops it, so none reaches the SVG, and
  the host's callbacks, the link ids and the error messages have U+FFFD
  in its place (`usv`).
- **No regular expressions** where a hand-written matcher does the same
  job, which is nearly always: Odin's library has no look-ahead and no
  back-reference, and a matcher is faster. Put the upstream pattern in a
  comment above its matcher, so a change of the pattern upstream is
  easy to find.
- **Order of iteration.** A `Map`, a `Set` and the keys of an object keep
  the order in which keys were added (an object puts keys that are
  integers first, in order). An Odin `map` has no order: where the
  upstream iterates one, keep the keys in a `[dynamic]` array beside it.
  `Array.prototype.sort` is stable, so use `slice.stable_sort_by` or
  `stable_sort_by_cmp`; a `sort()` with no function compares UTF-16 text.
- **Errors.** A function that can `throw` returns `^Error` as its last
  value (nil for none), so a caller passes it up with `or_return`. The
  message and the code are the upstream ones, word for word: the tests
  compare them.
- **Memory.** A render uses one arena, which is `context.allocator` for
  all of its work, and the caller empties the arena after it has copied
  the SVG. Port code frees nothing, as the upstream frees nothing.
- **Names in the output.** Where the upstream writes its own name into
  the SVG (class names, ids, CSS variables such as `--…-fg`), the port
  writes `diagram` (`diagram-flowchart`, `--diagram-fg`). The oracle
  makes the same change in the expected output. The upstream name is in
  no file of this folder but `LICENSE` and `UPSTREAM`.
- **Text widths** come from a `Text_Measurer` (a procedure and its
  data). The tests use the upstream table of widths (`metricsMeasurer`),
  and the app gives one that measures with the font of the page.

## Known differences

- **A link to a host that is not ASCII.** JavaScript reads the host of a
  link through UTS #46 (NFC, the IDNA mapping table, the `xn--` checks,
  the Bidi rule), which the port does not have. So that the port never
  draws a link that JavaScript does not draw, or a different one, it
  refuses a host with a character that is not ASCII (other than a few
  that map to ASCII exactly) and a host with an `xn--` label: no link is
  drawn, as for an invalid URL. JavaScript draws the link where the host
  is a valid name, such as `http://é.com`, `http://例え.jp` or
  `http://xn--9ca.com`. `shared/js_url.odin` has the details.

- **Settings nested very deeply.** The upstream merges the settings of an
  init directive with recursion, until the stack runs out: the directive's
  `catch` then ignores the rest of it. Where the stack runs out depends on
  the engine and the thread (about 5,500 levels in Node, about 24,500 in
  JavaScriptCore). The port merges with no recursion and stops at 5,000
  levels (`MERGE_DEPTH` in `shared/preprocess.odin`), as if the stack had
  run out there.

## Shared parts for the types

The upstream files that several types import are ported, so that the port
of a type changes no shared code. They are `diagrams/common/` (package
`diagram_common`) and two layouts of `layout/`. Each name below is the
upstream name in `snake_case`; where the port differs, the line says why.

- **`tokens.odin`** (`tokens.ts`), the tokenizer of the types that
  Mermaid defines with Langium grammars. `tokenize(src, types, diagram)
  -> (Tokens, ^Error)` tries the `Token_Type`s of a table in order.
  `Tokens` has `kinds`, `starts`, `ends` (byte offsets) and `src`. A
  type is a literal (`pattern`), or a regular expression, which the port
  writes as a `Matcher :: proc(src, at, type) -> int` (`regex`, and
  `opener`): the end of the match at byte `at`, or -1. `longer` names the
  longer alternatives (the first type of the table with each name), where
  the upstream lists the objects. `scanner` and `match` are a `Scanner ::
  proc(src, at, previous, type, state) -> int`: a `scanner` keeps what it
  remembers of the text in its `Scan_State` (zero at the start of each
  text), as the closure that the upstream makes once per text does. The
  data that the upstream's closures capture is in the type: `word`,
  `rest`, `tag`. The types of the upstream: `ACC_DESCR`, `ACC_TITLE`,
  `TITLE`, `STRING`, `NEWLINE`, `WHITESPACE`, `YAML`, `DIRECTIVE`,
  `SINGLE_LINE_COMMENT` (constants), `keyword(word)` and
  `title_before(rest: Matcher)` (`proc "contextless"`, so that a table
  can be a package variable). `with(type, name, longer)` is the
  upstream's `{ ...type, name, longer }`. Values: `title_value`,
  `acc_title_value`, `acc_descr_value`, `string_value` (of a STRING
  token). The class `Reader` is a struct and procedures: `reader_make(tokens,
  types, diagram)`, `reader_kind`, `reader_text(r, index = -1)`,
  `reader_take`, `reader_accept(r, kind) -> bool`, `reader_expect(r, kind)
  -> (string, ^Error)` and `reader_fail(r, expected) -> ^Error`, which
  return the error that the upstream throws. The tables that a table of
  types needs are made once for each table and kept for the program, as
  the upstream's `WeakMap` keeps them; renders on several threads share
  them behind a lock. Make a table a package variable, not a table for
  each text.
- **`acc_descr.odin`** (`accDescr.ts`): `acc_descr(name = "ACC_DESCR") ->
  Token_Type`.
- **`scan.odin`** (`scan.ts`), for the Jison lexers of journey and
  timeline: `Scan_Tokens` (the upstream's `Tokens`, a name that
  `tokens.odin` takes), `line_end`, `keyword_at`, `skip_trivia`,
  `accessibility(src, p, out: ^Scan_Tokens, first) -> int`. Offsets are bytes.
- **`caseless.odin`**: `word_at(src, at, word) -> bool`.
- **`outline.odin`** (`outline.ts`), the grammar of mindmap and kanban:
  `Outline_T` (the upstream's `T`), `token_name`, `Outline_Tokens`,
  `NODE_TYPE`, `get_type(start, end) -> int`, `tokenize_outline(src,
  kanban)` (the upstream's `tokenize`) and `parse_outline(src, db,
  kanban) -> ^Error`. `Outline_Db` is the interface: `add_node(data,
  level, id, descr, type, shape_data: Maybe(string)) -> ^Error` (the
  error that the upstream's throws), `decorate_node(data, Decoration)`,
  and `get_type` (nil for `get_type`). A `level` is counted in UTF-16 units.
- **`fit.odin`**: `plain_label` and `fit_label(raw, measurer, size, max,
  base = {}) -> Label`. **`fit_text.odin`**: `fit_text(text, max, size,
  min, measurer, style = {}) -> (Fitted, bool)`, false for the upstream's
  undefined.
- **`generics.odin`**: `parse_generic_types(input) -> string`.
  **`icon.odin`**: `icon_svg(name, x, y, side, icons:
  Maybe(Icon_Resolver)) -> string`.
- **`layout/components.odin`**: `wrap_components(nodes, edges, width, gap)
  -> (Compound_Result, bool)`, false for undefined.
  **`layout/lanes.odin`**: `lane_layout(nodes, edges, dir, opt, lane_pad
  = 24) -> Compound_Result` (the upstream's `laneLayout`).

These files have no oracle of their own. `diagrams/common/testdata/make_cases.mts`
runs their TypeScript in Node on generated inputs (random text with the
characters that each one treats apart, non-ASCII and lone surrogates
among them, and the random graphs of the upstream's tests) and writes
what each call gives into `*_cases_test.odin` tables; the tests call the
port on the same inputs and compare. For `lane_layout` and
`wrap_components` they compare the bits of every number (a hash for each
graph, and every number for a few). The upstream's tests of
`lanes.ts` and of `parseGenericTypes` are ported too.

## The tests

`oracle/make.mjs` renders each input of the upstream corpus, of the
string literals in the upstream tests and website, and of
`oracle/found/<type>.json` (inputs where a fuzzer found the port
different) with the JavaScript build that the web view ships, and writes
`oracle/expected/<type>.json`. `diagram_test.odin` renders the same
inputs with the library and compares the SVG text, or the code and the
message of the error.

Those renders use the default options. The script also renders a list of
its own for each type (`OPTION_CASES`) with options that are not the defaults (`maxWidth`, the limits,
`responsive`, a `config`, the fonts, links and images, and an icon and a
math resolver that both sides define the same way) and writes
`oracle/expected/<type>-options.json`, with the options of each case as
JSON. `options_match_upstream` applies the same options through `render`
and compares the SVG and the links.

`diagrams/<type>/testdata/make_model.mjs` runs the upstream TypeScript
parser on the same inputs, on the inputs that the upstream's tests of the
type give to the parser (for a sequence diagram both the source as the
test wrote it, with its directives, and the text that the parser got
after the preprocessing, each with the config that the test gave in the
options, which the model test gives again), and on a list of its own, and
writes the model
that each one parses to (or the error) to `testdata/model.json`, with the
upstream version. `model_test.odin` compares the model of the port. The
script leaves out an input over the limit of 50,000 characters; the test
makes one to check the limit.

Both scripts write "diagram" in an input where it names the upstream,
before they render it, so the input and its output agree. The JSON files
and the `*_cases_test.odin` tables are generated (`.gitattributes` keeps
them out of diffs).

    node markdown-core/pkg/diagram/oracle/make.mjs <upstream repository> flowchart sequence
    node markdown-core/pkg/diagram/diagrams/flowchart/testdata/make_model.mjs <upstream repository>
    node markdown-core/pkg/diagram/diagrams/sequence/testdata/make_model.mjs <upstream repository>
    node --experimental-transform-types markdown-core/pkg/diagram/diagrams/common/testdata/make_cases.mts <upstream repository>
    node markdown-core/pkg/diagram/shared/testdata/make_math.mjs
    odin test markdown-core/pkg/diagram -all-packages

Make the oracle first: the model script reads its inputs. `-all-packages`
runs the tests of every package of the library (the layout, `shared`, the
diagram types, and the oracle and model tests of the top package);
`markdown-core/test.sh` runs them with the other tests of the core.

A type is done when all of its cases are equal. `registry.odin` lists the
types that are done, and the test reads the file of each of them.

`bench/` times the same inputs, each rendered through `render_into`, as the
app renders them, for each type that is done:

    odin run markdown-core/pkg/diagram/bench -o:speed -- 200

The time of one diagram (the mean of the passes after the first), and the
same inputs rendered by the JavaScript build in Node 24, on an M-series Mac
(2026-12-01):

| Type | Port, first pass | Port, later passes | JavaScript, first pass | JavaScript, later passes |
| --- | --- | --- | --- | --- |
| flowchart | 0.025 ms | 0.014 ms | 0.135 ms | 0.053 ms |
| sequence | 0.011 ms | 0.010 ms | 0.077 ms | 0.033 ms |

## Use

`render(source, options)` renders with `context.allocator`, which the
caller sets to an arena. `render_into(source, options, allocator)` renders
in an arena that it keeps for the calling thread, copies the SVG (or the
error) into `allocator`, and empties the arena for the next render (or
frees it, when the render made it larger than 4 MiB). `error_free(err,
allocator)` frees an error that it returned, with the text it copied. A
host callback may call `render_into` again on the same thread: that
render gets an arena of its own. A thread that has
called `render_into` calls `render_free` before it ends. Call
`register_all` (or `register`) once first, before any render. The
palette, the math, the icons and the source positions of a render are
package variables, as in the upstream, but `@(thread_local)`: renders on
different threads run at the same time, with no lock.

The host's callbacks (the `Text_Measurer`, the `Icon_Resolver` and the
`Math_Resolver` of the options) run inside the render, with
`context.allocator` set to the render's arena. What they return (icon
markup, math markup) can be allocated there, as the render reads it before
it ends. A host must not keep anything that it allocates there: the arena
is emptied after the render. Memory that the host keeps comes from an
allocator of its own.
