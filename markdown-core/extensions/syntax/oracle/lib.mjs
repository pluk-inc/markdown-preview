// What the programs of the oracle share: the highlighter that the web
// view ships, the rules of the app's style sheet, and the runs of color
// roles that the web page shows for a text (`expected`). See `make.mjs`.
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

export const here = path.dirname(fileURLToPath(import.meta.url));
export const repo = path.resolve(here, '../../../..');
const vendor = path.join(repo, 'macos/md-preview/Vendor/Highlight');
const build = fs.readdirSync(vendor).find((name) => name.endsWith('.min.js'));
export const version = fs.readFileSync(path.join(vendor, fs.readdirSync(vendor).find((name) => name.endsWith('-VERSION'))), 'utf8').trim();
export const highlighter = createRequire(import.meta.url)(path.join(vendor, build));

// The roles, in the order of their numbers. `plain` is the color of the text.
export const ROLES = ['plain', 'keyword', 'string', 'comment', 'doc-keyword', 'number', 'type', 'builtin',
  'declaration', 'function', 'variable', 'preprocessor', 'attribute', 'url'];
const ITALIC = 1, BOLD = 2, ADDED = 4, DELETED = 8;

// The text of the app's style sheet, as the Swift source has it.
export const sheet = /static let highlightThemeCSS = """\n([\s\S]*?)\n\s*"""/.exec(
  fs.readFileSync(path.join(repo, 'macos/md-preview/Rendering/MarkdownHTML+Highlight.swift'), 'utf8'))[1];

// The rules of the app's style sheet: selectors of classes (a compound, or
// an ancestor compound and a compound), and what they set.
function readRules() {
  const css = sheet;
  const rules = [];
  for (const [, selectors, body] of css.matchAll(/([^{}]+)\{([^{}]*)\}/g)) {
    const set = {};
    const color = /(?:^|;|\s)color:\s*var\(--hl-([a-z-]+)\)/.exec(body);
    if (color) set.role = ROLES.indexOf(color[1]);
    if (color && set.role < 0) throw new Error(`no role ${color[1]}`);
    if (/font-style:\s*italic/.test(body)) set.flags = ITALIC;
    if (/font-weight:\s*600/.test(body)) set.flags = BOLD;
    if (/background-color:/.test(body)) set.flags = color[1] === 'variable' ? ADDED : DELETED;
    for (const selector of selectors.split(',')) {
      const chain = selector.trim().split(/\s+/).map((compound) => compound.split('.').filter(Boolean));
      if (chain.length > 2) throw new Error(`selector ${selector}`);
      rules.push({ chain, set, weight: chain.flat().length });
    }
  }
  return rules;
}
export const rules = readRules();

function styleOf(stack) {
  // The color and the font styles go down to the children; so does the
  // background, which shows behind them.
  const style = { role: 0, flags: 0 };
  for (let depth = 0; depth < stack.length; depth += 1) {
    const classes = stack[depth];
    let best = null;
    for (const rule of rules) {
      const own = rule.chain[rule.chain.length - 1];
      if (!own.every((name) => classes.includes(name))) continue;
      if (rule.chain.length === 2 &&
          !stack.slice(0, depth).some((above) => rule.chain[0].every((name) => above.includes(name)))) continue;
      if (rule.set.flags) style.flags |= rule.set.flags;
      if (rule.set.role !== undefined && (!best || rule.weight >= best.weight)) best = rule;
    }
    if (best) style.role = best.set.role;
  }
  return style;
}

const ENTITIES = { '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&#x27;': "'" };
const OPTION = /(^|[\s=])(-{1,2}[A-Za-z][A-Za-z0-9-]*)(?=$|[=\s;&|)])/gm;
const PROTECTED = ['hljs-comment', 'hljs-string', 'hljs-meta', 'hljs-attr'];

// The runs of the markup that the highlighter gave for `source`.
export function runsOf(html, source, shellOptions) {
  const runs = [];
  const stack = [];
  let at = 0; // bytes of the source so far
  const add = (text, style) => {
    const length = Buffer.byteLength(text);
    if (length > 0 && (style.role !== 0 || style.flags !== 0)) {
      const last = runs[runs.length - 1];
      if (last && last[1] === at && last[2] === style.role && last[3] === style.flags) last[1] = at + length;
      else runs.push([at, at + length, style.role, style.flags]);
    }
    at += length;
  };
  const plain = (escaped) => escaped.replace(/&(?:amp|lt|gt|quot|#x27);/g, (entity) => ENTITIES[entity]);
  let i = 0;
  while (i < html.length) {
    if (html[i] === '<') {
      const close = html.indexOf('>', i);
      const tag = html.slice(i, close + 1);
      if (tag.startsWith('</')) stack.pop();
      else stack.push((/class="([^"]*)"/.exec(tag)?.[1] ?? '').split(/\s+/).filter(Boolean));
      i = close + 1;
      continue;
    }
    let next = html.indexOf('<', i);
    if (next < 0) next = html.length;
    const text = html.slice(i, next);
    const style = styleOf(stack);
    if (shellOptions && !stack.some((classes) => PROTECTED.some((name) => classes.some((c) => c.includes(name))))) {
      // The options of a command, as the app marks them in the escaped text.
      const option = styleOf([...stack, ['hljs-attr']]);
      let cursor = 0;
      for (const match of text.matchAll(OPTION)) {
        const start = match.index + match[1].length;
        add(plain(text.slice(cursor, start)), style);
        add(match[2], option);
        cursor = start + match[2].length;
      }
      add(plain(text.slice(cursor)), style);
    } else {
      add(plain(text), style);
    }
    i = next;
  }
  if (at !== Buffer.byteLength(source)) throw new Error(`the markup has ${at} bytes of text, the source ${Buffer.byteLength(source)}`);
  return runs;
}

// A text as the host gives it: well-formed, with no carriage return.
export function hostText(text) {
  return text.toWellFormed().replace(/\r\n?/g, '\n');
}

// The runs that the web page shows for a text in a language.
export function expected(language, source) {
  const html = highlighter.highlight(source, { language, ignoreIllegals: true }).value;
  return runsOf(html, source, language === 'bash');
}

// The texts of a language: the tests of the upstream repository, and the
// samples beside this file. Each is a name and a path.
export function filesOf(upstream, language) {
  const files = [];
  for (const kind of ['markup', 'detect']) {
    const folder = path.join(upstream, 'test', kind, language);
    if (!fs.existsSync(folder)) continue;
    for (const name of fs.readdirSync(folder).sort()) {
      if (name.endsWith('.txt') && !name.includes('.expect.')) files.push([`${kind}/${name}`, path.join(folder, name)]);
    }
  }
  const samples = path.join(here, 'samples', language);
  if (fs.existsSync(samples)) {
    for (const name of fs.readdirSync(samples).sort()) {
      if (name.endsWith('.txt')) files.push([`samples/${name}`, path.join(samples, name)]);
    }
  }
  return files;
}

// The file of expected runs, as a text.
export function fileText(cases) {
  return JSON.stringify({ version, roles: ROLES, cases }, null, 1).replace(/\[\n\s+(\d+),\n\s+(\d+),\n\s+(\d+),\n\s+(\d+)\n\s+\]/g, '[$1, $2, $3, $4]') + '\n';
}
