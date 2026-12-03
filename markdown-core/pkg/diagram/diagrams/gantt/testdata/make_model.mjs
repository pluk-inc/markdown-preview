// Makes model.json, the expected models of the gantt model test (model_gantt_test.odin of the
// library's top package): for each input, the gantt model that the upstream TypeScript parses
// from it (its preprocessing, `parseGantt` and `GanttDb`, called as the upstream's `parse` calls
// them) and the tasks that `getTasks` schedules from it, or the error that either throws, as one
// line of canonical text. The test writes the same text from the Odin port. The schedule is in
// UTC at the time that oracle/make.mjs uses, as in the test.
//
//   node --experimental-transform-types \
//     markdown-core/pkg/diagram/diagrams/gantt/testdata/make_model.mjs <upstream repository>
//
// The inputs are the gantt cases of oracle/expected/gantt.json, the inputs that the upstream's
// gantt tests (tests/compat/gantt, tests/gantt/dates.test.ts; the oracle test needs the grammar's own parser) give to the parser and that the cases do not
// have, the inputs of `EXTRA` below, and the charts that `generated` makes.
// The copy of the upstream, the run of its tests and the writer are oracle/model_harness.mjs.
import { prepare, q, val, rec, list, fields, entries, errorRecord } from '../../../oracle/model_harness.mjs';

// Dates are read in the local time zone: the schedule is in UTC, as in the test.
process.env.TZ = 'UTC';
const ORACLE_NOW = Date.UTC(2024, 0, 10, 10, 30);
const h = prepare(import.meta.url, 'gantt', ['tests/compat/gantt', 'tests/gantt']);
h.record('src/diagrams/gantt/parser.ts', 'export function parseGantt(src: string, db: GanttBuilder): void {', 'src', { outer: false });
const { register, parse } = await h.load('src/core.ts');
const { gantt } = await h.load('src/diagrams/gantt/index.ts');
register(gantt);

const time = (d) => (d === undefined ? 'undefined' : d === null ? 'null' : 'n:' + String(+d));

function dumpModel(db) {
  const model = rec([
    ...['title', 'accTitle', 'accDescr', 'dateFormat', 'axisFormat', 'tickInterval', 'todayMarker', 'includes', 'excludes', 'inclusiveEndDates', 'topAxis', 'displayMode', 'weekday', 'weekend', 'sections'].map((k) => [k, val(db[k])]),
    ['links', entries(db.links)],
    [
      'tasks',
      list(db.tasks, (t) =>
        rec([
          ...['id', 'task', 'section', 'active', 'done', 'crit', 'milestone', 'vert', 'order', 'classes', 'prevTaskId'].map((k) => [k, val(t[k])]),
          ['raw', fields(t.raw, ['data', 'start', 'end'])],
        ])
      ),
    ],
  ]);
  let schedule;
  try {
    schedule = list(db.getTasks(ORACLE_NOW), (t) =>
      rec([
        ['startTime', time(t.startTime)],
        ['endTime', time(t.endTime)],
        ['renderEndTime', time(t.renderEndTime)],
        ['processed', val(t.processed)],
        ['manualEndTime', val(t.manualEndTime)],
      ])
    );
  } catch (error) {
    schedule = rec([
      ['code', q(error.code ?? 'internal')],
      ['message', q(String(error.message))],
    ]);
  }
  return model.slice(0, -1) + ',' + q('schedule') + ':' + schedule + '}';
}

// Only an error of the parser is a case: an error of `dumpModel` other than one of the schedule
// stops the script before it writes the file.
function dump(source) {
  let db;
  try {
    db = parse(source);
  } catch (error) {
    return errorRecord(error);
  }
  return dumpModel(db);
}

// Inputs for the parts of the port that the cases above reach little: text above ASCII (columns
// of errors are counted in UTF-16 units), blanks other than the space, the formats of dates and
// their readers, durations, references, excluded and included days, links, and the errors.
const EXTRA = [
  'gantt\n😀 task :a, 2024-01-01, 1d\n  é :\n',
  'gantt\ndateFormat　YYYY-MM-DD\ntitle　Plan\nsection　S\nA :a, 2024-01-01, 2d\n',
  'gantt\naccTitle:   t  \naccDescr {\n  one\n\n   two\n}\n',
  'gantt\naccDescr: d\nA :2024-01-01, 1d\n',
  'gantt\ndateFormat DD-MM-YYYY\nexcludes weekends, 10-01-2024 Sunday\nincludes 13-01-2024\nweekend friday\nA :a, 08-01-2024, 10d\nB :b, after a, 3d\n',
  'gantt\ndateFormat HH:mm\nA :a, 09:30, 90m\nB :b, after a, 1.5h\nC :c, 10:00, until b\n',
  'gantt\ndateFormat x\nA :a, 0, 1000ms\nB :b, 86400000, 2d\n',
  'gantt\ndateFormat X\nA :a, 1704067200, 1w\n',
  'gantt\ndateFormat MMM D YYYY\nA :a, Jan 5 2024, 3d\nB :b, Foo 5 2024, 3d\n',
  'gantt\ndateFormat Do MMMM YYYY\nA :a, 1st March 2024, 2d\nB :b, 22nd June 2024, 2d\n',
  'gantt\ndateFormat hh:mm a\nA :a, 01:30 pm, 2h\nB :b, 12:00 am, 1h\n',
  'gantt\ndateFormat YYYY-MM-DDTHH:mm:ssZ\nA :a, 2024-01-01T10:00:00+05:30, 3h\n',
  'gantt\ndateFormat YYYY-MM-DD HH:mm ZZ\nA :a, 2024-01-01 10:00 -0800, 1d\n',
  'gantt\ndateFormat Q YYYY\nA :a, 3 2024, 1M\n',
  'gantt\ndateFormat YYYY [week] w\nA :a, 2024 week 3, 1d\n',
  'gantt\ndateFormat LT\nA :a, 2024-01-01, 1d\n',
  'gantt\ndateFormat GGGG-[W]WW\nA :a, 2024-W02, 1d\n',
  'gantt\ndateFormat YY-M-D\nA :a, 24-1-5, 1d\nB :b, 69-1-5, 1d\n',
  'gantt\ndateFormat D\nA :a, 5, 1d\n',
  'gantt\ndateFormat YYYY-MM-DD\nA :a, Jan 5 2024 10:00 GMT+0200, 1d\nB :b, 2024-01-05T10:00, 2y\nC :c, 1/2/24, 0.5M\n',
  'gantt\ndateFormat YYYY-MM-DD\nA :a, 2024-01-31, 1M\nB :b, 2024-02-29, 1y\nC :c, 2024-01-01, 3x\n',
  'gantt\ndateFormat YYYY-MM-DD\ninclusiveEndDates\nA :a, 2024-01-01, 2024-01-03\nB :b, after a, 2024-01-05\n',
  'gantt\ndateFormat YYYY-MM-DD\nA :a, after b c, 1d\nB :b, after a, 1d\nC :c, 2024-01-01, until  zz \n',
  'gantt\ndateFormat YYYY-MM-DD\nA :a, after  !, 1d\n',
  'gantt\ndateFormat YYYY-MM-DD\nA :a, 2024-01-01, 1d\nA2 :a, 2024-02-01, 1d\nB :b, after a, 1d\nclick a,b href "https://e.com"\nclick b call f(1)\nclick a href "x" call g()\n',
  'gantt\ndateFormat YYYY-MM-DD\nA :active, done, crit, milestone, a, 2024-01-01, 1d\nV :vert, v, 2024-01-02, 0d\nB : 2d\n',
  'gantt\ndateFormat YYYY-MM-DD\nA :a, 99999-01-01, 1d\n',
  'gantt\ndateFormat YYYY-MM-DD\nA :a, +010000-01-01, 1d\n',
  'gantt\ntopAxis\ntickInterval 1week\nweekday friday\ntodayMarker stroke:#f00\naxisFormat %d %b\nA :a, 2024-01-01, 1d\n',
  'gantt\nexcludes sunday,MONDAY weekends\nincludes Saturday\nA :a, 2024-01-01, 10d\n',
  'gantt\nexcludes 2024-01-02\nA :a, 2024-01-01, 2024-01-05\nB :b, 2024-01-01, 4d\n',
  'gantt\n%% comment\nA :a, 2024-01-01, 1d %% not\n',
  'gantt\n% one\n\n\nA :a, 2024-01-01, 1d\n',
  'gantt\n%%{init: {}}%%\n',
  'gantt\nclick\n',
  'gantt\nclick a\n',
  'gantt\nclick a call\n',
  'gantt\nclick a href "x" call\n',
  'gantt\nA\n',
  'gantt\n:x\n',
  'gantt\ndateFormat YYYY-MM-DD;A :a, 2024-01-01, 1d',
  '   gantt  \n\n\nA :a, 2024-01-01, 1d',
];

// Charts made from parts, the same each run: formats and their dates, durations, references,
// tags, excluded days, and the dates of the JavaScript parser.
function generated(count) {
  let seed = 7;
  const rnd = () => ((seed = (seed * 48271) % 2147483647) / 2147483647);
  const pick = (a) => a[Math.floor(rnd() * a.length)];
  const DATES = {
    'YYYY-MM-DD': ['2024-01-01', '2024-01-08', '2024-02-29', '2023-12-31', '2024-03-10', '2024-13-01'],
    'DD-MM-YYYY': ['01-01-2024', '15-01-2024', '31-02-2024'],
    'HH:mm': ['09:00', '23:30', '00:00', '24:00'],
    'x': ['0', '1704067200000', '-86400000'],
    'X': ['1704067200', '0'],
    'MMM D YYYY': ['Jan 5 2024', 'Feb 30 2024', 'Dec 1 1999'],
    'Do MMMM YYYY': ['1st March 2024', '2nd June 2024', '0th May 2024'],
    'hh:mm a': ['01:30 pm', '12:00 am', '12:15 pm'],
    'YYYY-MM-DD HH:mm ZZ': ['2024-01-01 10:00 +0100', '2024-01-01 10:00 -08:00'],
    'YY-M-D': ['24-1-5', '69-12-31', '68-1-1'],
    'D/M/YY HH:mm:ss.SSS': ['5/1/24 10:00:00.123', '31/1/24 23:59:59.999'],
    '': ['2024-01-01', 'Jan 5 2024 10:00', '2024-01-01T10:00:00+05:30'],
  };
  const out = [];
  for (let i = 0; i < count; i++) {
    const fmt = pick(Object.keys(DATES));
    const lines = ['gantt'];
    if (fmt) lines.push('dateFormat ' + fmt);
    if (rnd() < 0.3) lines.push('excludes ' + pick(['weekends', 'sunday monday', 'weekends ' + pick(DATES[fmt]), pick(DATES[fmt])]));
    if (rnd() < 0.15) lines.push('includes ' + pick(DATES[fmt]));
    if (rnd() < 0.15) lines.push('weekend friday');
    if (rnd() < 0.15) lines.push('inclusiveEndDates');
    const n = 1 + Math.floor(rnd() * 6);
    for (let k = 0; k < n; k++) {
      if (rnd() < 0.2) lines.push('section S' + k);
      const tags = rnd() < 0.3 ? pick(['crit, ', 'done, ', 'active, ', 'milestone, ', 'vert, ']) : '';
      const start = rnd() < 0.7 ? pick(DATES[fmt]) : k > 0 ? `after t${Math.floor(rnd() * k)}` : 'Jan 8 2024';
      const end = rnd() < 0.6 ? pick(['1d', '2w', '3h', '90m', '1.5d', '1M', '1y', '500ms', '0d', '2x']) : rnd() < 0.5 ? pick(DATES[fmt]) : k > 0 ? `until t${Math.floor(rnd() * k)}` : '1d';
      lines.push(rnd() < 0.2 ? `Task ${k} :${tags}${end}` : `Task ${k} :${tags}t${k}, ${start}, ${end}`);
    }
    out.push(lines.join('\n'));
  }
  return out;
}

await h.write({
  type: 'gantt',
  tests: ['tests/compat/gantt/gantt.spec.js', 'tests/gantt/dates.test.ts'],
  dump,
  extra: [...EXTRA, ...generated(600)],
});
