// Makes the case tables of the tests of the shared parts for the types: tokens_cases_test.odin,
// fit_cases_test.odin, scan_cases_test.odin and outline_cases_test.odin in diagrams/common, and
// lanes_cases_test.odin in layout. These upstream files have no oracle of their own: the script
// runs their TypeScript on generated inputs and writes what each call gives, and the tests call
// the port on the same inputs.
//
//   node --experimental-transform-types --no-warnings \
//     markdown-core/pkg/diagram/diagrams/common/testdata/make_cases.mts <upstream repository>
//
// With Node 24: a later Node may not have the option.
//
// Node runs the upstream's TypeScript with its types taken out (and each `const enum` made an
// object): the script copies `src` to a temporary folder, and there makes each `.js` import a
// `.ts` one. The random inputs come from the upstream's generator (tests/support/corpus.ts), so
// that the Odin tests can make the same graphs.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const OUT = path.resolve(here, '../../..');
const repo = process.argv[2];
if (!repo) {
  console.error('usage (Node 24): node --experimental-transform-types make_cases.mts <upstream repository>');
  process.exit(2);
}

// The copy that Node can run. It goes when the script ends, also when a step throws.
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'diagram-cases-'));
process.on('exit', () => fs.rmSync(work, { recursive: true, force: true }));
fs.cpSync(path.join(repo, 'src'), path.join(work, 'src'), { recursive: true });
for (const file of fs.readdirSync(path.join(work, 'src'), { recursive: true, encoding: 'utf8' })) {
  if (!file.endsWith('.ts')) continue;
  const full = path.join(work, 'src', file);
  const text = fs.readFileSync(full, 'utf8');
  fs.writeFileSync(full, text.replace(/(from\s+|import\s*\(\s*|import\s+)(['"])(\.[^'"]*?)\.js\2/g, '$1$2$3.ts$2'));
}
const load = (file: string): Promise<any> => import(pathToFileURL(path.join(work, 'src', file)).href);
const tok = await load('diagrams/common/tokens.ts');
const { accDescr } = await load('diagrams/common/accDescr.ts');
const { fitLabel, plainLabel } = await load('diagrams/common/fit.ts');
const { fitText } = await load('diagrams/common/fit-text.ts');
const scan = await load('diagrams/common/scan.ts');
const { wordAt } = await load('diagrams/common/caseless.ts');
const { parseGenericTypes } = await load('diagrams/common/generics.ts');
const { iconSvg } = await load('diagrams/common/icon.ts');
const outline = await load('diagrams/common/outline.ts');
const { wrapComponents } = await load('layout/components.ts');
const { laneLayout } = await load('layout/lanes.ts');
const { cnode } = await load('layout/compound.ts');
const { metricsMeasurer } = await load('text/measurer.ts');
// The upstream's name, which it writes into the class of an icon: the port writes "diagram".
const upstream = JSON.parse(fs.readFileSync(path.join(repo, 'package.json'), 'utf8')).name;
type CNode = any;
type CEdge = any;
type Dir = string;
type Label = any;

// tests/support/corpus.ts
function random(seed: number): () => number {
  let state = seed >>> 0;
  return () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state / 4294967296;
  };
}
function randomText(rnd: () => number, pieces: string[], max: number): string {
  let s = '';
  const n = 1 + Math.floor(rnd() * max);
  for (let i = 0; i < n; i++) s += pieces[Math.floor(rnd() * pieces.length)];
  return s;
}

// An Odin string literal of the text as WTF-8 (a lone surrogate as its three bytes).
function lit(s: string): string {
  const bytes: number[] = [];
  for (let i = 0; i < s.length; i++) {
    let c = s.charCodeAt(i);
    if (c >= 0xd800 && c <= 0xdbff && i + 1 < s.length) {
      const d = s.charCodeAt(i + 1);
      if (d >= 0xdc00 && d <= 0xdfff) {
        c = 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00);
        i++;
      }
    }
    if (c < 0x80) bytes.push(c);
    else if (c < 0x800) bytes.push(0xc0 | (c >> 6), 0x80 | (c & 63));
    else if (c < 0x10000) bytes.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
    else bytes.push(0xf0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
  }
  let out = '"';
  for (const b of bytes) {
    if (b === 0x22) out += '\\"';
    else if (b === 0x5c) out += '\\\\';
    else if (b >= 0x20 && b < 0x7f) out += String.fromCharCode(b);
    else out += '\\x' + b.toString(16).padStart(2, '0');
  }
  return out + '"';
}
const ints = (a: number[]): string => `{${a.join(', ')}}`;
const strs = (a: string[]): string => `{${a.map(lit).join(', ')}}`;

// The UTF-16 indexes where a code point starts, and the length.
function starts(s: string): number[] {
  const out: number[] = [];
  for (let i = 0; i < s.length; i++) {
    out.push(i);
    const c = s.charCodeAt(i);
    if (c >= 0xd800 && c <= 0xdbff && i + 1 < s.length) {
      const d = s.charCodeAt(i + 1);
      if (d >= 0xdc00 && d <= 0xdfff) i++;
    }
  }
  out.push(s.length);
  return out;
}

function header(files: string): string {
  return (
    `// Expected values come from the upstream TypeScript (${files}),\n` +
    `// run with Node on the same inputs, with the upstream's name in the output written as "diagram".\n` +
    `// Generated by diagrams/common/testdata/make_cases.mts: do not edit.\n`
  );
}

// ---------------------------------------------------------------- f64 bits
const f64 = new Float64Array(1);
const u64 = new BigUint64Array(f64.buffer);
const FNV_OFFSET = 0xcbf29ce484222325n;
const FNV_PRIME = 0x100000001b3n;
const MASK = 0xffffffffffffffffn;
class Hash {
  h = FNV_OFFSET;
  n = 0;
  add(x: number): void {
    f64[0] = x;
    let v = u64[0];
    for (let k = 0; k < 8; k++) {
      this.h ^= v & 0xffn;
      this.h = (this.h * FNV_PRIME) & MASK;
      v >>= 8n;
    }
    this.n++;
  }
  hex(): string {
    return '0x' + this.h.toString(16).padStart(16, '0');
  }
}

// ================================================================ tokens.ts
{
  const PIECES = [
    'accDescr', 'accTitle', 'title', ':', ' ', '  ', '\t', '\n', '\r', '\r\n', '%%', '%', '%%{', '}%%', '{', '}', '---',
    '-', '"', "'", '\\', 'a', 'x', 'é', '😀', ' ', ' ', '　', '\ud800', 'pie', 'showData', 'b-c', '_1', 'e%%',
  ];
  const rnd = random(7);
  const texts: string[] = [];
  for (let i = 0; i < 400; i++) texts.push(randomText(rnd, PIECES, 10));
  texts.push('', 'accDescr', 'accDescr {', 'accDescr { a\n b }', '---\n---', '---\nx\n---\n---\n', '---\n---x', '%%{init}%%', '%%{a}%%x}%%\n',
    'title', 'title x', 'titles', 'title-x', 'title %%c', '"a\\"b"', '"a\\\nb"', "'é\\😀'", 'pie%%', 'pie ', 'pie x');

  const ID: tok.TokenType = { name: 'ID', pattern: /[\w]([-\w]*\w)?/y };
  const patterns: [string, RegExp][] = [
    ['ACC_DESCR', tok.ACC_DESCR.pattern as RegExp],
    ['ACC_TITLE', tok.ACC_TITLE.pattern as RegExp],
    ['TITLE', tok.TITLE.pattern as RegExp],
    ['TITLE_BEFORE', tok.titleBefore(String.raw`[-\w]*\w`).pattern as RegExp],
    ['STRING', tok.STRING.pattern as RegExp],
    ['NEWLINE', tok.NEWLINE.pattern as RegExp],
    ['WHITESPACE', tok.WHITESPACE.pattern as RegExp],
    ['YAML', tok.YAML.pattern as RegExp],
    ['YAML_OPENER', tok.YAML.opener!],
    ['DIRECTIVE', tok.DIRECTIVE.pattern as RegExp],
    ['DIRECTIVE_OPENER', tok.DIRECTIVE.opener!],
    ['SINGLE_LINE_COMMENT', tok.SINGLE_LINE_COMMENT.pattern as RegExp],
    ['KEYWORD_PIE', tok.keyword('pie').pattern as RegExp],
    ['KEYWORD_DOTS', tok.keyword('a.b').pattern as RegExp],
    ['ID', ID.pattern as RegExp],
  ];
  const matchCases: string[] = [];
  for (const [name, re] of patterns) {
    for (const text of texts) {
      const ends: number[] = [];
      let any = false;
      for (const at of starts(text)) {
        re.lastIndex = at;
        const end = re.test(text) ? re.lastIndex : -1;
        if (end >= 0) any = true;
        ends.push(end);
      }
      if (any || texts.indexOf(text) % 8 === 0) matchCases.push(`\t{${lit(name)}, ${lit(text)}, ${ints(ends)}},`);
    }
  }

  // The values of tokens: the text of a match, or random text.
  const valueCases: string[] = [];
  const values = (fn: string, f: (t: string) => string, re: RegExp | undefined): void => {
    for (const text of texts) {
      let input = text;
      if (re !== undefined) {
        let found: string | undefined;
        for (const at of starts(text)) {
          re.lastIndex = at;
          if (re.test(text)) {
            found = text.slice(at, re.lastIndex);
            break;
          }
        }
        if (found === undefined) continue;
        input = found;
      }
      let out: string;
      try {
        out = f(input);
      } catch {
        continue;
      }
      valueCases.push(`\t{${lit(fn)}, ${lit(input)}, ${lit(out)}},`);
    }
  };
  values('title', tok.titleValue, tok.TITLE.pattern as RegExp);
  values('acc_title', tok.accTitleValue, tok.ACC_TITLE.pattern as RegExp);
  values('acc_descr', tok.accDescrValue, tok.ACC_DESCR.pattern as RegExp);
  values('string', tok.stringValue, tok.STRING.pattern as RegExp);
  for (const t of ['accDescr {\n  a  b \n\n\n  c\t\t d  \r\n\r\n e   f\n}', 'accDescr{x \n y}', 'accDescr {  }', 'accDescr {\n\n}', 'x accDescr:  a   b  ', 'accDescr: a %% b']) {
    valueCases.push(`\t{"acc_descr", ${lit(t)}, ${lit(tok.accDescrValue(t))}},`);
  }
  for (const t of ['"a\\b\\f\\n\\r\\t\\v\\0\\x\\\\\\""', '"\\😀"', "'\\é'"]) valueCases.push(`\t{"string", ${lit(t)}, ${lit(tok.stringValue(t))}},`);

  // Tables of token types, tokenized.
  const SHOW = 0;
  const optionValue = (pattern: RegExp, option: number): tok.Scanner => (src, at, previous) => {
    pattern.lastIndex = at;
    if (!pattern.test(src)) return -1;
    const end = pattern.lastIndex;
    if (previous === option) return end;
    const rest = /[-\w]*\w/y;
    rest.lastIndex = end;
    return rest.test(src) ? -1 : end;
  };
  const T1: tok.TokenType[] = [
    { name: 'show', pattern: 'show', longer: [ID] },
    tok.YAML,
    tok.DIRECTIVE,
    tok.SINGLE_LINE_COMMENT,
    tok.ACC_DESCR,
    tok.ACC_TITLE,
    tok.titleBefore(String.raw`[-\w]*\w`),
    { ...tok.keyword('pie'), longer: [ID] },
    tok.keyword('showData'),
    { name: ':', pattern: ':' },
    { name: '-', pattern: '-', longer: [tok.YAML] },
    { name: 'BOOL', pattern: /true|false/y, match: optionValue(/true|false/y, SHOW), first: 'tf' },
    tok.STRING,
    tok.NEWLINE,
    tok.WHITESPACE,
    ID,
  ];
  const T2: tok.TokenType[] = [accDescr('DESCR'), { name: '{', pattern: '{' }, { name: '}', pattern: '}' }, tok.NEWLINE, tok.WHITESPACE, ID];
  const TPIECES = [...PIECES, 'true', 'false', 'show', 'show true', 'show-x', 'truex', 'pie-x', 'showData'];
  const tokenCases: string[] = [];
  const trnd = random(99);
  const tinputs: string[] = [];
  for (let i = 0; i < 600; i++) tinputs.push(randomText(trnd, TPIECES, 12));
  tinputs.push('', 'pie showData\ntitle My %% c\naccTitle: t\naccDescr {\n x\n}\n"s"', '---\na: 1\n---\npie', 'show true\nshow false x', 'accDescr { a\naccDescr { b', 'accDescr {', 'accDescr: x\naccDescr {y}');
  for (const [tableName, table] of [['T1', T1], ['T2', T2]] as const) {
    for (const src of tinputs) {
      if (table === T2 && !src.includes('accDescr') && tinputs.indexOf(src) % 4 !== 0) continue;
      let line: string;
      try {
        const t = tok.tokenize(src, table, 'test');
        // Reader: the message of `fail` at each token, and of `expect` of type 0 there.
        const fails: string[] = [];
        for (let i = 0; i < t.kinds.length; i++) {
          const r = new tok.Reader(t, table, 'test');
          r.i = i;
          try {
            r.expect(0);
            fails.push('ok');
          } catch (e) {
            const err = e as { message: string; line: number; column: number };
            fails.push(`${err.message}|${err.line}|${err.column}`);
          }
        }
        const u = (a: number[]) => a.map((x) => x);
        line = `\t{.${tableName}, ${lit(src)}, ${ints(t.kinds)}, ${ints(u(t.starts))}, ${ints(u(t.ends))}, ${strs(fails)}, ""},`;
      } catch (e) {
        const err = e as { message: string; line: number; column: number };
        line = `\t{.${tableName}, ${lit(src)}, {}, {}, {}, {}, ${lit(`${err.message}|${err.line}|${err.column}`)}},`;
      }
      tokenCases.push(line);
    }
  }

  fs.writeFileSync(
    `${OUT}/diagrams/common/tokens_cases_test.odin`,
    header('src/diagrams/common/tokens.ts and accDescr.ts') +
      `package diagram_common\n\n` +
      `// The end of a match (a UTF-16 index, or -1) at each character of the text, and at its end.\n` +
      `Match_Case :: struct {\n\tpattern: string,\n\ttext:    string,\n\tends:    []int,\n}\n\n` +
      `Value_Case :: struct {\n\tfn:       string,\n\tinput:    string,\n\texpected: string,\n}\n\n` +
      `// Offsets in UTF-16 units. \`fails\` is, for each token, what \`reader_expect\` of type 0 there gives:\n` +
      `// "ok", or the message, line and column of the error. \`error\` is the error of \`tokenize\`.\n` +
      `Token_Case :: struct {\n\ttable:  Test_Table,\n\tsrc:    string,\n\tkinds:  []int,\n\tstarts: []int,\n\tends:   []int,\n\tfails:  []string,\n\terror:  string,\n}\n\n` +
      `@(rodata)\nMATCH_CASES := []Match_Case {\n${matchCases.join('\n')}\n}\n\n` +
      `@(rodata)\nVALUE_CASES := []Value_Case {\n${valueCases.join('\n')}\n}\n\n` +
      `@(rodata)\nTOKEN_CASES := []Token_Case {\n${tokenCases.join('\n')}\n}\n\n`
  );
  console.log('tokens', matchCases.length, valueCases.length, tokenCases.length);
}

// ================================================================ fit.ts, fit-text.ts
{
  const dumpLabel = (l: Label): string =>
    l.lines.map((line) => line.map((s) => `${s.text}\u0001${s.style}\u0001${s.width}`).join('\u0002')).join('\u0003') +
    '|' + l.widths.map(String).join(',') + '|' + [l.width, l.height, l.size, l.lineHeight].map(String).join(',');
  const PIECES = ['word', ' ', '  ', 'a', 'Supercalifragilistic', '<br>', '<BR/>', '<br >', '<b>', '</b>', '<', '&amp;', '&#35;', '&x', '#', ';', ':fa-', 'fa:fa-car', 'ﬂ°°abc¶ß', 'ﬂ°x¶ß', 'é', '😀', '　', '\n', '\t', '*', '_', 'W', 'iiii', '\ud800'];
  const rnd = random(3);
  const cases: string[] = [];
  for (let i = 0; i < 500; i++) {
    const text = randomText(rnd, PIECES, 10);
    const size = [10, 12, 14, 16.5][Math.floor(rnd() * 4)];
    const max = [-1, 0, 8, 30, 60, 120, 400][Math.floor(rnd() * 7)];
    const base = [0, 1, 2, 4, 5][Math.floor(rnd() * 5)];
    for (const fn of ['plain', 'fit']) {
      const f = fn === 'plain' ? plainLabel : fitLabel;
      cases.push(`\t{${lit(fn)}, ${lit(text)}, ${size}, ${max}, ${base}, ${lit(dumpLabel(f(text, metricsMeasurer, size, max, base)))}},`);
    }
  }
  const textCases: string[] = [];
  const trnd = random(4);
  const TPIECES = ['word', ' ', 'W', 'i', 'Mmmm', 'é', '😀', '　', ' ', 'abc def', '\ud800'];
  for (let i = 0; i < 400; i++) {
    const text = i === 0 ? '' : randomText(trnd, TPIECES, 8);
    const max = [-5, 0, 4, 10, 25, 50, 90, 300][Math.floor(trnd() * 8)];
    const size = [12, 16, 20.5][Math.floor(trnd() * 3)];
    const min = [6, 8, 9.5, 30][Math.floor(trnd() * 4)];
    const style = [0, 1, 4, 8][Math.floor(trnd() * 4)];
    const r = fitText(text, max, size, min, metricsMeasurer, style);
    textCases.push(`\t{${lit(text)}, ${max}, ${size}, ${min}, ${style}, ${lit(r === undefined ? 'undefined' : `${r.text}|${r.size}|${r.width}`)}},`);
  }
  fs.writeFileSync(
    `${OUT}/diagrams/common/fit_cases_test.odin`,
    header('src/diagrams/common/fit.ts and fit-text.ts, with metricsMeasurer') +
      `package diagram_common\n\n` +
      `// A label as text: the spans of each line (text, style and width), the widths of the lines, and\n` +
      `// the width, height, size and line height.\n` +
      `Label_Case :: struct {\n\tfn:       string,\n\ttext:     string,\n\tsize:     f64,\n\tmax:      f64,\n\tbase:     u8,\n\texpected: string,\n}\n\n` +
      `Fit_Text_Case :: struct {\n\ttext:     string,\n\tmax:      f64,\n\tsize:     f64,\n\tmin:      f64,\n\tstyle:    u8,\n\texpected: string,\n}\n\n` +
      `@(rodata)\nLABEL_CASES := []Label_Case {\n${cases.join('\n')}\n}\n\n` +
      `@(rodata)\nFIT_TEXT_CASES := []Fit_Text_Case {\n${textCases.join('\n')}\n}\n\n`
  );
  console.log('fit', cases.length, textCases.length);
}

// ================================================================ scan.ts, caseless.ts, generics.ts, icon.ts
{
  const PIECES = ['accDescr', 'AccTitle', 'accdescr', 'ACCTITLE', ':', ' ', '\t', '\n', '\r', '%', '%{', '#', '{', '}', 'x', 'é', ' ', ' ', '😀', 'title', 'TITLE', 'x-axis', 'X-AXIS'];
  const rnd = random(5);
  const cases: string[] = [];
  for (let i = 0; i < 400; i++) {
    const src = randomText(rnd, PIECES, 10);
    const at = starts(src);
    const trivia: number[] = [];
    const acc: string[] = [];
    const key: number[] = [];
    const words: number[] = [];
    for (const p of at) {
      trivia.push(scan.skipTrivia(src, p));
      const out: scan.Tokens = { types: [], texts: [], starts: [] };
      const end = scan.accessibility(src, p, out, 10);
      acc.push([end, ...out.types.map((t, k) => `${t},${out.starts[k]},${out.texts[k]}`)].join('\u0001'));
      key.push((scan.keywordAt(src, p, 'accdescr') ? 1 : 0) | (scan.keywordAt(src, p, 'acctitle') ? 2 : 0));
      words.push((wordAt(src, p, 'title') ? 1 : 0) | (wordAt(src, p, 'x-axis') ? 2 : 0) | (wordAt(src, p, 'acctitle') ? 4 : 0));
    }
    cases.push(`\t{${lit(src)}, ${ints(trivia)}, ${strs(acc)}, ${ints(key)}, ${ints(words)}, ${ints(at.map((p) => scan.lineEnd(src, p)))}},`);
  }

  const GPIECES = ['~', '~', ',', ', ', 'a', 'List', 'K', ' ', '<', '>', '~T~', '(', ')', 'é', '😀'];
  const grnd = random(6);
  const generics: string[] = [];
  for (let i = 0; i < 600; i++) {
    const input = randomText(grnd, GPIECES, 12);
    generics.push(`\t{${lit(input)}, ${lit(parseGenericTypes(input))}},`);
  }
  for (const input of ['List~int~', 'Map~K,V~', 'Array~Array~string~~', 'a~b', 'plain', '~a~b~', 'a~b,c~d', 'a~,~b', ',~a~,']) generics.push(`\t{${lit(input)}, ${lit(parseGenericTypes(input))}},`);

  const icons: string[] = [];
  const resolver = (name: string): string | undefined => (name.startsWith('a') ? `<path d="${name}"/>` : undefined);
  const names = ['a', 'b', 'a<b>&"\'', 'box &amp; x', 'é😀', 'b\ud800', 'mdi:home', ''];
  const nums = [0, -1.5, 12.345, 1e21, 0.004, -0.005, 100];
  for (const name of names) {
    for (let k = 0; k < nums.length; k++) {
      const x = nums[k], y = nums[(k + 2) % nums.length], side = nums[(k + 4) % nums.length];
      for (const withIcons of [false, true]) {
        const svg = iconSvg(name, x, y, side, withIcons ? resolver : undefined).replaceAll(`${upstream}-icon`, 'diagram-icon');
        icons.push(`\t{${lit(name)}, ${x}, ${y}, ${side}, ${withIcons}, ${lit(svg)}},`);
      }
    }
  }
  fs.writeFileSync(
    `${OUT}/diagrams/common/scan_cases_test.odin`,
    header('src/diagrams/common/scan.ts, caseless.ts, generics.ts and icon.ts') +
      `package diagram_common\n\n` +
      `// For each character of the text and its end (UTF-16 indexes): \`skip_trivia\`, \`accessibility\` with\n` +
      `// first = 10 (the end, then each token as "type,start,text", joined by U+0001), \`keyword_at\` of\n` +
      `// "accdescr" (1) and "acctitle" (2), \`word_at\` of "title" (1), "x-axis" (2) and "acctitle" (4),\n` +
      `// and \`line_end\`.\n` +
      `Scan_Case :: struct {\n\tsrc:      string,\n\ttrivia:   []int,\n\taccess:   []string,\n\tkeywords: []int,\n\twords:    []int,\n\tline_end: []int,\n}\n\n` +
      `Generics_Case :: struct {\n\tinput:    string,\n\texpected: string,\n}\n\n` +
      `// The resolver gives \`<path d="name"/>\` for a name that starts with "a", and nothing for another.\n` +
      `Icon_Case :: struct {\n\tname:     string,\n\tx:        f64,\n\ty:        f64,\n\tside:     f64,\n\ticons:    bool,\n\texpected: string,\n}\n\n` +
      `@(rodata)\nSCAN_CASES := []Scan_Case {\n${cases.join('\n')}\n}\n\n` +
      `@(rodata)\nGENERICS_CASES := []Generics_Case {\n${generics.join('\n')}\n}\n\n` +
      `@(rodata)\nICON_CASES := []Icon_Case {\n${icons.join('\n')}\n}\n\n`
  );
  console.log('scan', cases.length, generics.length, icons.length);
}

// ================================================================ outline.ts
{
  const PIECES = ['mindmap', 'kanban', 'MindMap', '\n', '\n', '  ', '    ', '\t', 'root', 'id', '((', '))', '(', ')', '[', ']', '{{', '}}', '"', '"`', '`"', '`',
    '::icon(', 'fa fa-x', '::: cls', '%% c', '@{', 'shape: rect', 'label: "x\n  y"', '}', '-)', '(-', 'é', '😀', ' ', ' ', '\r\n', '#', 'boom', 'x@y', '^', 'mindmapx'];
  const rnd = random(8);
  const cases: string[] = [];
  const inputs: string[] = [];
  for (let i = 0; i < 900; i++) {
    const head = ['mindmap\n', 'kanban\n', '', '%% c\nmindmap\n', '  \nkanban\n'][Math.floor(rnd() * 5)];
    inputs.push(head + randomText(rnd, PIECES, 12));
  }
  inputs.push('mindmap\n  root((Root))\n    A[A]\n    B(B)\n      ::icon(fa fa-book)\n    C)C(\n    D{{D}}\n    E))E((\n    F(-F-)\n  :::urgent',
    'kanban\n  todo[Todo]\n    t1[Task]@{ assigned: "x", priority: \'High\' }\n  done\n    t2@{ label: "a\n   b" }', 'mindmap', 'kanban', '', 'mindmap\n  "a"', 'mindmap\n root\n  boom');
  for (const src of inputs) {
    for (const kanban of [false, true]) {
      const t = outline.tokenize(src, kanban);
      const calls: string[] = [];
      const db: outline.OutlineDb = {
        getType(start, end) {
          calls.push(`get|${start}|${end}`);
          return outline.getType(start, end);
        },
        addNode(level, id, descr, type, shapeData) {
          if (id === 'boom') throw new Error('boom');
          calls.push(`add|${level}|${id}|${descr}|${type}|${shapeData === undefined ? '-' : `=${shapeData}`}`);
        },
        decorateNode(d) {
          calls.push(d.icon !== undefined ? `icon|${d.icon}` : `class|${d.class}`);
        },
      };
      let error = '';
      try {
        outline.parseOutline(src, db, kanban);
      } catch (e) {
        const err = e as { message: string; line?: number; column?: number };
        error = `${err.message}|${err.line ?? 0}|${err.column ?? 0}`;
      }
      cases.push(`\t{${lit(src)}, ${kanban}, ${ints(t.types)}, ${strs(t.texts)}, ${ints(t.starts)}, ${strs(calls)}, ${lit(error)}},`);
    }
  }
  fs.writeFileSync(
    `${OUT}/diagrams/common/outline_cases_test.odin`,
    header('src/diagrams/common/outline.ts') +
      `package diagram_common\n\n` +
      `// The tokens (starts in UTF-16 units), the calls that \`parse_outline\` makes on the database\n` +
      `// ("get|start|end", "add|level|id|descr|type|shape data", "icon|…", "class|…"), and the error\n` +
      `// ("message|line|column"). The shape data is "-" for none, else "=" and its text. The database\n` +
      `// fails with "boom" for a node with the id "boom".\n` +
      `Outline_Case :: struct {\n\tsrc:    string,\n\tkanban: bool,\n\ttypes:  []int,\n\ttexts:  []string,\n\tstarts: []int,\n\tcalls:  []string,\n\terror:  string,\n}\n\n` +
      `@(rodata)\nOUTLINE_CASES := []Outline_Case {\n${cases.join('\n')}\n}\n\n`
  );
  console.log('outline', cases.length);
}

// ================================================================ components.ts, lanes.ts
{
  const OPTIONS = { nodeSep: 40, edgeSep: 16, rankSep: 48, portSep: 20 };
  const DIRS: Dir[] = ['TB', 'BT', 'LR', 'RL'];
  const hashLayout = (h: Hash, nodes: CNode[], edges: CEdge[]): void => {
    for (const c of nodes) {
      h.add(c.x);
      h.add(c.y);
      h.add(c.w);
      h.add(c.h);
      h.add(c.padTop);
    }
    for (const e of edges) {
      h.add(e.route.length);
      for (const v of e.route) h.add(v);
      h.add(e.labelX);
      h.add(e.labelY);
    }
  };

  // components: random parts, laid out by hand.
  const componentGraph = (seed: number): { nodes: CNode[]; edges: CEdge[]; width: number; gap: number } => {
    const rnd = random(seed);
    const int = (n: number): number => Math.floor(rnd() * n);
    const nodes: CNode[] = [];
    const count = 1 + int(20);
    for (let i = 0; i < count; i++) {
      const c = cnode(10 + int(100), 10 + int(60), i > 0 && rnd() < 0.2 ? int(i) : -1);
      c.x = int(800) - 100 + rnd();
      c.y = int(600) - 50;
      nodes.push(c);
    }
    const edges: CEdge[] = [];
    for (let k = 0, m = int(count); k < m; k++) {
      const route: number[] = [];
      for (let p = 0, points = 2 + int(3); p < points; p++) route.push(int(900) - 100 + rnd(), int(700) - 50, int(2));
      const labelled = rnd() < 0.3;
      edges.push({ src: int(count), dst: int(count), minlen: 1, labelW: labelled ? 20 + int(80) : 0, labelH: labelled ? 18 : 0, route, labelX: int(800), labelY: int(600) });
    }
    return { nodes, edges, width: [100, 300, 800, 2000][int(4)], gap: [0, 10, 24.5][int(3)] };
  };
  const components: string[] = [];
  for (let seed = 1; seed <= 400; seed++) {
    const g = componentGraph(seed);
    const r = wrapComponents(g.nodes, g.edges, g.width, g.gap);
    const h = new Hash();
    if (r !== undefined) {
      h.add(r.width);
      h.add(r.height);
    }
    hashLayout(h, g.nodes, g.edges);
    components.push(`\t{${seed}, ${r !== undefined}, ${h.hex()}, ${h.n}},`);
  }

  // lanes: the random graphs of tests/layout/lanes.test.ts.
  function edge(src: number, dst: number, labelW = 0, labelH = 0): CEdge {
    return { src, dst, minlen: 1, labelW, labelH, route: [], labelX: 0, labelY: 0 };
  }
  function group(parent = -1): CNode {
    const node = cnode(0, 0, parent);
    node.isGroup = true;
    node.padX = 20;
    node.padTop = 36;
    node.padBottom = 20;
    node.minW = 60;
    return node;
  }
  function randomGraph(seed: number): { nodes: CNode[]; edges: CEdge[]; dir: Dir } {
    const rnd = random(seed);
    const int = (n: number): number => Math.floor(rnd() * n);
    const nodes: CNode[] = [];
    const leaves: number[] = [];
    const lanes: number[] = [];
    const leafCount = 1 + int(30);
    const laneCount = 1 + int(5);
    const inner: number[] = [];
    const innerLane: number[] = [];
    for (let i = 0; i < leafCount; i++) {
      nodes.push(cnode(30 + int(120), 24 + int(60)));
      leaves.push(i);
    }
    for (let k = 0; k < laneCount; k++) {
      lanes.push(nodes.length);
      nodes.push(group());
    }
    for (let k = 0; k < int(4); k++) {
      const lane = lanes[int(laneCount)];
      inner.push(nodes.length);
      innerLane.push(lane);
      nodes.push(group(lane));
    }
    for (const i of leaves) {
      if (inner.length > 0 && rnd() < 0.25) {
        const g = int(inner.length);
        nodes[i].parent = inner[g];
      } else {
        nodes[i].parent = lanes[int(laneCount)];
      }
    }
    const edges: CEdge[] = [];
    for (let k = 0, count = int(leafCount * 2); k < count; k++) {
      const labelled = rnd() < 0.3;
      edges.push(edge(int(leafCount), int(leafCount), labelled ? 20 + int(80) : 0, labelled ? 18 : 0));
    }
    if (rnd() < 0.3) edges.push(edge(lanes[0], leaves[0]));
    return { nodes, edges, dir: DIRS[int(4)] };
  }
  const lanes: string[] = [];
  for (const pad of [24, 12]) {
    for (let seed = 1; seed <= 300; seed++) {
      const g = randomGraph(seed);
      const r = laneLayout(g.nodes, g.edges, g.dir, OPTIONS, pad);
      const h = new Hash();
      h.add(r.width);
      h.add(r.height);
      hashLayout(h, g.nodes, g.edges);
      lanes.push(`\t{${seed}, ${pad}, ${h.hex()}, ${h.n}},`);
    }
  }
  // Full numbers of a few graphs, to find where a difference starts.
  const bits: string[] = [];
  for (const seed of [1, 2, 3, 42]) {
    const g = randomGraph(seed);
    const r = laneLayout(g.nodes, g.edges, g.dir, OPTIONS);
    const values = [r.width, r.height];
    for (const c of g.nodes) values.push(c.x, c.y, c.w, c.h, c.padTop);
    for (const e of g.edges) values.push(e.route.length, ...e.route, e.labelX, e.labelY);
    bits.push(`\t{${seed}, {${values.map((v) => { f64[0] = v; return '0x' + u64[0].toString(16); }).join(', ')}}},`);
  }
  fs.writeFileSync(
    `${OUT}/layout/lanes_cases_test.odin`,
    header('src/layout/components.ts and lanes.ts') +
      `package diagram_layout\n\n` +
      `// The FNV-1a hash of the bits of every number of the result (the size, then x, y, w, h and pad_top\n` +
      `// of each node, then the length of the route, the route, label_x and label_y of each edge), and\n` +
      `// how many numbers there are. The graphs are the random ones of the tests.\n` +
      `Components_Case :: struct {\n\tseed:    int,\n\twrapped: bool,\n\thash:    u64,\n\tcount:   int,\n}\n\n` +
      `Lanes_Case :: struct {\n\tseed:  int,\n\tpad:   f64,\n\thash:  u64,\n\tcount: int,\n}\n\n` +
      `// The bits of each number, in that order, for a few graphs with the padding of 24.\n` +
      `Lanes_Bits :: struct {\n\tseed: int,\n\tbits: []u64,\n}\n\n` +
      `@(rodata)\nCOMPONENTS_CASES := []Components_Case {\n${components.join('\n')}\n}\n\n` +
      `@(rodata)\nLANES_CASES := []Lanes_Case {\n${lanes.join('\n')}\n}\n\n` +
      `@(rodata)\nLANES_BITS := []Lanes_Bits {\n${bits.join('\n')}\n}\n\n`
  );
  console.log('layout', components.length, lanes.length);
}
