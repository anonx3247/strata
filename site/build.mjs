// Builds the data behind the presentation (site/tour.html, and the landing page site/index.html) by running the
// real `strata` CLI: every command output and every snapshot of a codebase
// shown on the page (its definitions by `strata header`, verdicts by `verify
// --json`, holes by `holes --json`, changes by `diff --json`) is recorded
// here. Outputs of code in the spec's syntax, which this compiler doesn't run yet, are written by hand in app.js and marked illustrative.
//
//   tools/bootstrap.sh && node site/build.mjs   (or STRATA=PATH node site/build.mjs)
//
// Writes site/data/*.js (one `STRATA[...] = {...}` per scene). The docs are a
// site of their own, built by docs-site/.

import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, realpathSync, writeFileSync, readFileSync, readdirSync, existsSync, mkdirSync, rmSync, cpSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { signatures, specRewriter, deep } from './spec-syntax.mjs';

const SITE = dirname(fileURLToPath(import.meta.url));
const ROOT = dirname(SITE);
const STRATA = process.env.STRATA || join(ROOT, 'target/strata');
const EX = join(ROOT, 'examples');
const WORK = realpathSync(mkdtempSync(join(tmpdir(), 'strata-site-')));

/** Run strata in `cwd`, return its output as a terminal shows it (stdout and stderr, interleaved). */
function run(cwd, args, input) {
  const r = spawnSync('sh', ['-c', '"$0" "$@" 2>&1', STRATA, ...args], { cwd, input, encoding: 'utf8', env: { ...process.env, NO_COLOR: '1' } });
  // (what `verify` found, kept for the codebase's snapshots, as a viewer would show it)
  if (args[0] === 'verify' && !args.includes('--json')) keepVerdicts(cwd, args.slice(1));
  // (unused-definition warnings: true of a slide's small program, and noise on the slide)
  return { out: r.stdout.replace(/^warning: .* is never (used|read|built)\b.*\n/gm, ''), code: r.status };
}
/** Only what strata writes on standard output, as JSON. */
function json(cwd, args) {
  const r = spawnSync(STRATA, args, { cwd, encoding: 'utf8', maxBuffer: 1 << 28, env: { ...process.env, NO_COLOR: '1' } });
  try { return JSON.parse(r.stdout); } catch { throw new Error(`strata ${args.join(' ')} in ${cwd}: no JSON:\n${r.stdout}${r.stderr}`); }
}
function git(cwd, ...args) { return execFileSync('git', args, { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }); }
// (`(cached)`: what an earlier build verified, which a first run on the reader's machine wouldn't say)
const clean = s => s.replaceAll(WORK, '~').replaceAll(' (cached)', '').replace(/\s+$/, '');

/** A package's module files (`main.strata`, `shop/orders.strata`), and the module each holds. */
function modules(dir, sub = '') {
  const out = [];
  for (const e of readdirSync(join(dir, sub), { withFileTypes: true })) {
    if (e.name.startsWith('.')) continue;
    const rel = sub ? `${sub}/${e.name}` : e.name;
    if (e.isDirectory()) out.push(...modules(dir, rel));
    else if (e.name.endsWith('.strata')) out.push({ file: rel, module: rel.replace(/\.strata$/, '').replaceAll('/', '.') });
  }
  return out.sort((a, b) => a.file.localeCompare(b.file));
}

/** Top-level definitions of printed source, in order, each with its doc comments. */
function chunks(src) {
  const cs = [];
  for (const l of src.trimEnd().split('\n')) {
    if (!cs.length || (l && !/^[\s}]/.test(l) && cs.at(-1).at(-1) === '' && !cs.at(-1).every(x => x === '' || x.startsWith('//')))) cs.push([]);
    cs.at(-1).push(l);
  }
  return cs.map(c => c.join('\n').trim());
}

/** Each definition of the package as `strata header` lists it: kind, name, hashes, what it uses, its text (no docs). */
function definitions(dir) {
  const out = [];
  for (const { file, module } of modules(dir)) {
    const q = n => module === 'main' ? n : `${module}.${n}`;
    const texts = chunks(run(dir, ['header', file, '--text']).out);
    // the table of contents, up to the lists after it (`variants:`, `refers to:`); a `use` is listed like a definition and printed as one
    const all = run(dir, ['header', file]).out.split('\n').slice(1);
    const end = all.findIndex(l => /^\S.*:$/.test(l));
    const ds = [];
    for (const l of end < 0 ? all : all.slice(0, end)) {
      let m;
      if ((m = /^(\S+)\s+(?:pub )?(.+)$/.exec(l))) ds.push({ kind: m[1], name: q(m[2].trim()), deps: [] });
      else if ((m = /^\s+(?:id #\w+\s+)?#(\w+)\s+interface #(\w+)/.exec(l))) Object.assign(ds.at(-1), { hash: m[1], interface_hash: m[2] });
      else if ((m = /^\s+uses (.+)$/.exec(l))) ds.at(-1).deps = m[1].split(', ').map(n => n.includes('.') ? n : q(n));
    }
    if (ds.length !== texts.length) throw new Error(`${file}: ${ds.length} definitions, ${texts.length} texts`);
    ds.forEach((d, i) => { d.text = texts[i].split('\n').filter((l, k, all) => !(l.startsWith('///') && all.slice(0, k).every(x => x.startsWith('///')))).join('\n'); });
    out.push(...ds.filter(d => d.kind !== 'use'));
  }
  return out;
}

/** The verdicts `verify` gave in each package, by function, with the hash of the definition they are about. */
const VERDICTS = new Map();
/** The definition a verdict's function is part of: itself, or the `impl` of its type (`MemDb.load`). */
function ownerOf(ds, fn) {
  const own = ds.find(d => d.name === fn);
  if (own) return own;
  return ds.find(d => d.kind === 'impl' && fn.startsWith(d.name.replace(/^(\w+\.)?impl .* for /, '$1') + '.'));
}
function keepVerdicts(dir, sel) {
  if (!existsSync(join(dir, 'strata.toml'))) return;
  const ds = definitions(dir);
  const kept = VERDICTS.get(dir) || new Map();
  for (const { fn, verdict } of json(dir, ['verify', ...sel, '--json'])) {
    const d = ownerOf(ds, fn);
    if (d) kept.set(fn, { owner: d.name, hash: d.hash, verdict });
  }
  VERDICTS.set(dir, kept);
}
/** The worst of a definition's verdicts (an `impl`'s methods'), still about what it is now. */
const WORST = ['counterexample', 'incomplete', 'skipped', 'fuzzed', 'assumed', 'proven'];
function verdictOf(dir, d) {
  const vs = [...(VERDICTS.get(dir)?.values() || [])].filter(v => v.owner === d.name && v.hash === d.hash).map(v => v.verdict);
  vs.sort((a, b) => WORST.indexOf(a.status) - WORST.indexOf(b.status));
  return vs[0] ? { status: vs[0].status, args: vs[0].args, message: vs[0].message } : null;
}

/** A package as a viewer showed it, made of what strata's commands print: its definitions, and its Changes view. */
function codebase(dir, label = '~/' + dir.split('/').pop()) {
  return {
    /** The definitions, what each uses, its holes, verdict and text. */
    state() {
      const holes = json(dir, ['holes', '--json']);
      const decls = definitions(dir).map(d => ({
        ...d,
        label: d.kind === 'test' ? d.name.replace(/^(\w+\.)?test "(.*)"$/, '$2') : d.name,
        holes: holes.filter(h => h.decl === d.name),
        verdict: verdictOf(dir, d),
        text: { 2: d.text },
      }));
      return { label, decls };
    },
    /** The state, and the Changes view: all steps (`strata diff --json`), and each step. */
    snap() {
      const state = this.state();
      const all = json(dir, ['diff', '--json']);
      const changes = { all };
      // (`--step K` counts as `strata diff` shows the steps: by patch, from 1)
      for (const s of all.steps || []) changes[s.id] = json(dir, ['diff', '--step', String(s.id + 1), '--json']);
      return { state, changes };
    },
    stop() {},
  };
}

function pkg(name, files) {
  const dir = join(WORK, name);
  mkdirSync(dir, { recursive: true });
  git(dir, 'init', '-q', '-b', 'main');
  git(dir, 'config', 'user.name', 'agent');
  git(dir, 'config', 'user.email', 'agent@example.com');
  run(dir, ['init']);
  for (const f of files) run(dir, ['add', f]);
  return dir;
}

const OUT = join(SITE, 'data');
// starts from an empty data/, except data/landing.js, which site/landing/record.mjs writes
mkdirSync(OUT, { recursive: true });
for (const f of readdirSync(OUT)) if (f !== 'landing.js') rmSync(join(OUT, f), { recursive: true, force: true });
// Each scene is written at the end, its code rewritten into the spec's syntax (spec-syntax.mjs):
// scenes of one codebase share the signatures their calls are named by.
const EMITTED = [];
const FAMILY = { orders: 'shop', session: 'shop', contract: 'shop', math: 'math', rename: 'tasks', features: 'features', verify: 'verify' };
function emit(name, value) { EMITTED.push([name, value]); }
function flush() {
  const strings = v => typeof v === 'string' ? [v] : Array.isArray(v) ? v.flatMap(strings) : v && typeof v === 'object' ? Object.values(v).flatMap(strings) : [];
  const rewriters = {};
  for (const fam of new Set(Object.values(FAMILY)))
    rewriters[fam] = specRewriter(signatures(EMITTED.filter(([n]) => FAMILY[n] === fam).flatMap(([, v]) => strings(v))));
  for (const [name, raw] of EMITTED) {
    const f = rewriters[FAMILY[name]];
    const value = deep(raw, f, d => realDiff(f(d.a), f(d.b), d.labels));
    writeFileSync(join(OUT, `${name}.js`), `// generated by site/build.mjs: do not edit\nSTRATA[${JSON.stringify(name)}] = ${JSON.stringify(value)};\n`);
    console.log(`  data/${name}.js  ${(JSON.stringify(value).length / 1024).toFixed(0)} KB`);
  }
}

/** The codebase as the page draws it: each definition, what it uses, its status, its source. */
function graph(state) {
  const names = new Set(state.decls.map(d => d.name));
  return state.decls.map(d => ({
    name: d.name, label: d.label, kind: d.kind, hash: d.hash, interface: d.interface_hash,
    deps: [...new Set(d.deps)].filter(n => names.has(n) && n !== d.name),
    holes: d.holes.length, verdict: d.verdict?.status ?? null,
    args: d.verdict?.args ?? null, message: d.verdict?.message ?? null,
    text: d.text?.['2'] ?? d.text?.['1'] ?? '',
  }));
}

// ───────────────────────── math: the verifier's tour ─────────────────────────
{
  const dir = pkg('math', [join(EX, 'math.strata')]);
  const verify = run(dir, ['verify']);
  const v = codebase(dir);
  emit('math', { verify: clean(verify.out), graph: graph((await v.snap()).state) });
  v.stop();
}

// ─────────────── orders: levels of detail, holes, a trace, the agent session ───────────────
/** What `git diff` would show for the module, were it a text file. */
/** A line diff of two texts, made when the scene is written, from both sides in the spec's syntax. */
function lineDiff(a, b, labels = ['a/main.strata', 'b/main.strata']) {
  if (a === b) return null;
  return { a, b, labels, lineDiff: true };
}
function realDiff(a, b, labels) {
  if (a === b) return null;
  const fa = join(WORK, 'a.txt'), fb = join(WORK, 'b.txt');
  writeFileSync(fa, a); writeFileSync(fb, b);
  const r = spawnSync('diff', ['-u', '--label', labels[0], '--label', labels[1], fa, fb], { encoding: 'utf8' });
  return r.stdout.trimEnd();
}
const ST = (s) => s.replace(/^\n/, '');
/** `strata run total`'s argument, as code. */
const TRACE_ARG = '[Line { sku: "tea", qty: 2, unit_price: 450 }, Line { sku: "cup", qty: 1, unit_price: 1200 }]';
const session = [];
const texts = []; // [before, after] of each step, as text
{
  const dir = pkg('shop', [join(EX, 'orders.strata')]);
  const v = codebase(dir);
  const levels = {};
  for (const l of [0, 1, 2]) levels[l] = run(dir, ['view', 'slice:Line', '--level', String(l)]).out;
  const trace = run(dir, ['run', 'total', TRACE_ARG, '--trace']);
  const badInput = run(dir, ['run', 'total', '[]']);

  /** One step of the session: a command (optionally with what was piped into it), its real output, the viewer after it. */
  async function step(s) {
    const before = run(dir, ['view', 'main']).out;
    const r = s.args ? run(dir, s.args, s.input) : { out: '', code: 0 };
    for (const t of s.then || []) r.out += '\n$ strata ' + t.join(' ') + '\n' + run(dir, t).out;
    if (s.hidden) for (const h of s.hidden) run(dir, h.args, h.input);
    const snap = await v.snap();
    const after = run(dir, ['view', 'main']).out;
    texts.push([before, after]);
    const linediff = lineDiff(before, after);
    session.push({ linediff, ...s, args: undefined, hidden: undefined, then: undefined, cmd: s.cmd ?? `strata ${s.args.join(' ')}`, input: s.input && ST(s.input), out: clean(r.out), code: r.code, ...snap });
    console.log(`  step ${session.length}: ${s.title}${r.code ? ` (exit ${r.code})` : ''}`);
  }

  await step({ who: 'you', title: 'A codebase, checked and verified', sel: 'refund', cmd: 'strata verify', args: ['verify'],
    say: 'An order system with refinement types, a `Db` trait and contracts. Everything is proven except `refund`, which is a hole.' });
  await step({ who: 'agent', title: 'The agent asks what is left to do', sel: 'refund', args: ['holes'],
    say: 'A hole comes with what is needed to fill it: the type to produce, what is in scope, and the contract the code must meet.' });
  await step({ who: 'agent', title: 'It fills the hole', sel: 'refund', args: ['edit', '-m', 'refund policy: fee of 5.00'], cmd: 'strata edit -m "refund policy: fee of 5.00"',
    input: `
/// Refund what was paid, minus a 5.00 handling fee.
fn refund(o: Order) -> Cents {
  match o {
    Pending { lines, .. } => total(lines) - 500,
    Shipped { .. } => 0,
    Cancelled { .. } => 0,
  }
}

test "refund keeps the handling fee" {
  line := Line { sku: "tea", qty: 2, unit_price: 450 }
  assert refund(Pending { id: "ord_abc123", lines: [line] }) == 400
}
`, say: 'With a test. The edit is checked against everything it touches, then committed. Only the body changed, so the edit checks again only what may look inside it: here, its test.' });
  await step({ who: 'agent', title: 'The tests pass', sel: 'refund', args: ['test'],
    say: 'Every test passes. They check the orders someone chose: a 9.00 order, refunded 4.00.' });
  await step({ who: 'agent', title: 'Verification finds the bug', sel: 'refund', args: ['verify', 'refund'],
    say: 'A refund is `Cents`, never below zero, for every order. The solver finds an order worth less than the fee, whose refund would be negative, and the verdict shows it.' });
  await step({ who: 'agent', title: 'It fixes it, and proves it', sel: 'refund', args: ['edit', '-m', 'refund: never below zero'], cmd: 'strata edit -m "refund: never below zero"',
    input: `
/// Refund what was paid, minus a 5.00 handling fee, never below zero.
fn refund(o: Order) -> Cents {
  match o {
    Pending { lines, .. } => max(total(lines) - 500, 0),
    Shipped { .. } => 0,
    Cancelled { .. } => 0,
  }
}
`, then: [['verify', 'refund']], say: 'Fixed, then `strata verify`: proven for every order.' });
  await step({ who: 'agent', title: 'A breaking change becomes holes', sel: 'refund', args: ['edit', '-m', 'coupons'], cmd: 'strata edit -m "coupons"',
    input: `
fn total(lines: NonEmpty[Line], coupon: Cents) -> Cents {
  max(sum(lines.map(line_total)) - coupon, 0)
}
`, say: '`total` now takes a coupon. Its two callers no longer check, so they become holes in a pending change, each with what it was and why it broke.' });
  await step({ who: 'agent', title: 'It fills them, and closes the change', sel: 'refund', cmd: 'strata edit', args: ['edit'],
    input: `
/// Refund what was paid, minus a 5.00 handling fee, never below zero.
fn refund(o: Order) -> Cents {
  match o {
    Pending { lines, .. } => max(total(lines, 0) - 500, 0),
    Shipped { .. } => 0,
    Cancelled { .. } => 0,
  }
}

test "totals" {
  lines := [
    Line { sku: "a", qty: 3, unit_price: 100 },
    Line { sku: "b", qty: 1, unit_price: 50 },
  ]
  assert total(lines, 0) == 350
  assert total(lines, 100) == 250
  assert discount(20000) == 18000
}
`, then: [['done']], hidden: [{ args: ['verify'] }], say: 'One logical change, recorded as one entry in the log and one git commit: three definitions.' });
  await step({ who: 'agent', title: 'A rename is one change', sel: 'Order', args: ['rename', 'Shipped', 'Sent'],
    say: 'Names are resolved in the tree, so renaming a variant updates every pattern, literal and test that uses it.' });
  await step({ who: 'agent', title: 'A broken edit is refused', sel: 'discount', args: ['edit'], cmd: 'strata edit',
    input: `
fn discount(amount: Cents) -> Cents {
  amount - "ten"
}
`, say: 'The edit doesn\'t check, so it is refused. The codebase is as it was.' });

  // one definition's history: the commits that changed `refund`, read as changes to it
  const hist = args => ({ cmd: `strata ${args.join(' ')}`, out: clean(run(dir, args).out) });
  const history = { short: hist(['history', 'refund', '--no-patch']), last: hist(['history', 'refund', '-n', '1']), now: run(dir, ['view', 'refund', '--level', '2']).out.trim() };

  // Two agents, two branches: B rewrites line_total, main renames it.
  git(dir, 'checkout', '-q', '-b', 'agent-b');
  const b = run(dir, ['edit', '-m', 'b: tidy line_total'], 'fn line_total(l: Line) -> Cents\n  ensures it == l.qty * l.unit_price {\n  l.unit_price * l.qty\n}\n');
  git(dir, 'checkout', '-q', 'main');
  const a = run(dir, ['rename', 'line_total', 'line_cost']);
  git(dir, 'checkout', '-q', 'agent-b');
  await step({ who: 'agent B', title: 'Two agents, one merge', sel: 'line_cost', args: ['sync', 'main'],
    say: 'Agent A renamed `line_total` on main while agent B rewrote its body on a branch. Git merges definition by definition, and the rename reaches B\'s code.' });
  const merge = {
    a: { cmd: 'strata rename line_total line_cost', out: clean(a.out) },
    b: { cmd: 'strata edit -m "b: tidy line_total"', input: 'fn line_total(l: Line) -> Cents\n  ensures it == l.qty * l.unit_price {\n  l.unit_price * l.qty\n}', out: clean(b.out) },
    sync: session.at(-1).out,
    graph: git(dir, 'log', '--oneline', '--graph').trim(),
    result: run(dir, ['view', 'line_cost,total', '--level', '2']).out.trim(),
  };
  // Only the merge's snapshot, without its large Changes history, is needed beyond this.
  v.stop();

  const holes = session[1].out;
  const at = t => session.findIndex(x => x.title === t);
  const couponsDiff = lineDiff(texts[at('A breaking change becomes holes')][0], texts[at('It fills them, and closes the change')][1]);
  emit('orders', { traceCmd: `strata run total '${TRACE_ARG}' --trace`, couponsDiff, levels, trace: clean(trace.out), badInput: clean(badInput.out), holes, merge, history, source: levels[3] });
  // the page draws each step's codebase as a graph; it needs the Changes view only for the diffs it shows
  const DIFFS = ['It fills them, and closes the change', 'A rename is one change', 'It fixes it, and proves it'];
  emit('session', session.map(x => ({ ...x, state: undefined, changes: DIFFS.includes(x.title) ? x.changes : undefined, graph: graph(x.state) })));
}

// ─────────────── contracts: tighten one, then change a signature ───────────────
{
  const dir = pkg('contract', [join(EX, 'orders.strata')]);
  // the example's `?refund_policy` hole is another story: fill it, so the only holes are this one's
  run(dir, ['edit', '-m', 'refund: nothing yet'], 'fn refund(o: Order) -> Cents {\n  0\n}\n');
  // and `due` calls `discount` too: in this story, `checkout` and the test are its only callers
  run(dir, ['edit', '-m', 'due: the total'], 'fn due(x: { id: OrderId, total: Cents, .. }) -> Cents\n  ensures it <= x.total {\n  x.total\n}\n');
  const discount = (params, req) => `/// 10% off orders of 100.00 or more.
fn discount(${params}) -> Cents
${req ? '  requires amount >= 100\n' : ''}  ensures it <= amount {
  if amount >= 10000 {
    amount - amount / 10
  } else {
    amount
  }
}
`;
  const checkout = call => `/// What the customer pays: the total, with the discount applied.
fn checkout(lines: NonEmpty[Line]) -> Cents {
  t := total(lines)
  if t >= 100 {
    ${call}
  } else {
    t
  }
}
`;
  const steps = [];
  const texts = [];
  const cv = codebase(dir);
  /** One step: a command, what was piped into it, and the commands run right after it; the codebase after it. */
  async function step(s) {
    const before = run(dir, ['view', 'main']).out;
    const r = run(dir, s.args, s.input);
    let out = clean(r.out);
    for (const t of s.then || []) out += '\n\n$ strata ' + t.join(' ') + '\n' + clean(run(dir, t).out);
    const after = run(dir, ['view', 'main']).out;
    texts.push([before, after]);
    steps.push({ ...s, args: undefined, then: undefined, cmd: s.cmd ?? `strata ${s.args.join(' ')}`, input: s.input?.trim(), out, linediff: lineDiff(before, after), graph: graph(await cv.state()) });
    console.log(`  contract ${steps.length}: ${s.title}`);
  }
  await step({ title: 'Today, checkout is proven', g: { checkout: 'pass' }, args: ['edit', '-m', 'checkout'], cmd: 'strata edit -m "checkout"', then: [['verify', 'checkout']],
    input: '/// What the customer pays: the total, with the discount applied.\nfn checkout(lines: NonEmpty[Line]) -> Cents {\n  discount(total(lines))\n}\n',
    say: '`checkout` applies `discount` to the total. Verified: proven.' });
  await step({ title: 'Tighten discount’s contract', g: { discount: 'changed', checkout: 'recheck', totals: 'recheck', lit: true }, args: ['edit', '-m', 'discount only from 1.00'], cmd: 'strata edit -m "discount only from 1.00"',
    input: discount('amount: Cents', true),
    say: 'One new line: `requires amount >= 100`. The interface changed, so the edit lists what depends on it, to be checked again.' });
  await step({ title: 'Verification finds the caller that breaks', g: { discount: 'changed', checkout: 'fail', totals: 'pass', bad: true }, args: ['verify', 'checkout'],
    say: '`checkout` is checked against the new contract, and the verdict comes with an input that breaks it: a basket under 1.00.' });
  await step({ title: 'Fix the caller', g: { discount: 'changed', checkout: 'pass', totals: 'pass' }, args: ['edit', '-m', 'checkout: no discount under 1.00'], cmd: 'strata edit -m "checkout: no discount under 1.00"', then: [['verify', 'checkout']],
    input: checkout('discount(t)'), say: '`checkout` now applies the discount only from 1.00. Proven again.' });
  await step({ title: 'Add a parameter: the callers become holes', g: { discount: 'changed', checkout: 'hole', totals: 'hole', lit: true }, args: ['edit', '-m', 'discount: members'], cmd: 'strata edit -m "discount: members"',
    input: discount('amount: Cents, member: Bool', true),
    say: '`discount` takes a `member` flag. Its two calls no longer check, so Strata turns them into holes in a pending change.' });
  await step({ title: 'See where the holes are', g: { discount: 'changed', checkout: 'hole', totals: 'hole' }, args: ['holes'],
    say: 'Each hole says what it was, why it broke, and what is in scope to fill it.' });
  await step({ title: 'Fill them, and close the change', g: { discount: 'changed', checkout: 'recheck', totals: 'recheck' }, args: ['edit'], cmd: 'strata edit', then: [['done']],
    input: checkout('discount(t, false)') + `
test "totals" {
  lines := [
    Line { sku: "a", qty: 3, unit_price: 100 },
    Line { sku: "b", qty: 1, unit_price: 50 },
  ]
  assert total(lines) == 350
  assert discount(20000, false) == 18000
}
`, say: '`strata done` records it all as one change, one commit: the new parameter, and the two calls that follow it.' });
  await step({ title: 'Verify everything', g: { discount: 'pass', checkout: 'pass', totals: 'pass' }, args: ['verify'],
    say: 'Every contract holds again, for every input.' });
  const at = t => steps.findIndex(x => x.title === t);
  const paramDiff = lineDiff(texts[at('Add a parameter: the callers become holes')][0], texts[at('Fill them, and close the change')][1]);
  emit('contract', { steps, paramDiff, changes: (await cv.snap()).changes });
  cv.stop();
}

// ─────────────── a rename in a larger codebase: what a line diff makes of it ───────────────
{
  const dir = join(WORK, 'tasks');
  cpSync(join(EX, 'tasks'), dir, { recursive: true });
  git(dir, 'init', '-q', '-b', 'main');
  git(dir, 'config', 'user.name', 'agent');
  git(dir, 'config', 'user.email', 'agent@example.com');
  git(dir, 'add', '-A'); git(dir, 'commit', '-qm', 'tasks');
  const mods = ['model', 'memory', 'print'];
  const text = () => mods.map(m => run(dir, ['view', m]).out).join('\n');
  const before = text();
  const r = run(dir, ['rename', 'Task', 'Job']);
  if (r.code) throw new Error('rename Task Job: ' + r.out);
  const diff = lineDiff(before, text(), ['a/tasks', 'b/tasks']);
  const v = codebase(dir);
  const snap = await v.snap();
  v.stop();
  const step = snap.changes.all.steps.at(-1).id;
  emit('rename', { cmd: 'strata rename Task Job', out: clean(r.out), updated: +(/updated (\d+) definitions/.exec(r.out)?.[1] ?? 0), modules: mods.length, diff, changes: { all: snap.changes.all, [step]: snap.changes[step] }, step });
}

// ─────────────── what the language does now: small programs, stored, run and verified ───────────────
/** Top-level definitions of rendered source by name (with their doc comments), in source order. */
function defs(src, names) {
  const chunks = [];
  for (const l of src.trimEnd().split('\n')) {
    if (!chunks.length || (l && !/^[\s}]/.test(l) && chunks.at(-1).at(-1) === '' && !chunks.at(-1).every(x => x === '' || x.startsWith('//')))) chunks.push([]);
    chunks.at(-1).push(l);
  }
  const name = c => (c.find(l => !l.startsWith('//') && l) || '').replace(/^(pub |extern c |capability |mock |distinct )*/, '');
  return chunks.filter(c => names.some(n => name(c).startsWith(n))).map(c => c.join('\n').trim()).join('\n\n');
}
/** `strata verify`'s lines about the package's own definitions (std's derived helpers left out). */
const own = o => {
  const out = []; let skip = false;
  for (const l of o.out.split('\n')) {
    if (/^\S/.test(l)) skip = /^[✓✗~≈○-] std\./.test(l);
    if (!skip) out.push(l);
  }
  return { ...o, out: out.join('\n') };
};
{
  const F = {};
  const ex = name => { const dir = join(WORK, 'ex-' + name); cpSync(join(EX, name), dir, { recursive: true }); return dir; };
  const out = (dir, args, input) => { const r = run(dir, args, input); return { cmd: `strata ${args.join(' ')}`, out: clean(r.out), code: r.code }; };
  /** A small package: the program stored with `strata edit` (which checks it), then shown as stored. */
  const file = (name, text) => {
    const dir = pkg('f-' + name, []);
    const r = run(dir, ['edit', '-m', name], text);
    if (r.code) throw new Error(`${name} doesn't check:\n${r.out}`);
    return { dir, src: run(dir, ['view', 'main']).out.trimEnd(), at: (...args) => out(dir, args) };
  };
  const unfile = o => o;

  // derive: code written by code, at compile time
  {
    const dir = ex('hello');
    const src = run(dir, ['view', 'main']).out;
    F.derive = {
      options: defs(src, ['type Options', 'derive CommandLine']), main: defs(src, ['fn main(']),
      help: out(dir, ['run', '--', '--help']), run_out: out(dir, ['run', '--', 'Ada', '--loud', '--times', '2']), bad: out(dir, ['run', '--', '--times', '11']),
    };
  }
  // std written in Strata: the regex parser
  {
    const f = file('regex', `from std.regex use parse, show

fn main() {
  match parse("(?i)ab|ac") {
    Ok(re) => print(show(re)),
    Err(e) => print(f"error: {e}"),
  }
}
`);
    F.std = { src: f.src, run_out: unfile(f.at('run')) };
  }
  for (const [k, v] of Object.entries(F)) console.log(`  feature ${k}`);
  emit('features', F);
}

// ─────────────── verification, on small programs ───────────────
{
  /** A small package from text: stored with `strata edit`, which checks it. */
  const prog = (name, text) => {
    const dir = pkg('v-' + name, []);
    const r = run(dir, ['edit', '-m', name], text);
    if (r.code) throw new Error(`${name} doesn't check:\n${r.out}`);
    return dir;
  };
  const out = (dir, args, input) => { const r = run(dir, args, input); return { cmd: `strata ${args.join(' ')}`, out: clean(r.out), code: r.code }; };
  const V = {};
  // what a contract says, and what the solver does with it
  {
    const dir = prog('contracts', `type Cents = Int
  where it >= 0

type Percent = Int
  where 0 <= it && it <= 100

/// A price after taking a percentage off.
fn discount(_price: Cents, _percent: Percent) -> Cents
  requires _price >= 100
  ensures it <= _price {
  _price - _price * _percent / 100
}

/// What the customer pays.
fn checkout(price: Cents) -> Cents {
  if price >= 100 {
    discount(price, 10)
  } else {
    price
  }
}

/// Half price, on everything.
fn sale(price: Cents) -> Cents {
  discount(price, 50)
}
`);
    const src = run(dir, ['view', 'main']).out;
    V.contracts = { types: defs(src, ['type Cents', 'type Percent']), discount: defs(src, ['fn discount']), callers: defs(src, ['fn checkout', 'fn sale']), verify: out(dir, ['verify']) };
  }
  // tests that pass, and the detail they missed
  {
    const dir = prog('shares', `type Cents = Int
  where it >= 0

/// Split a bill between people.
fn shares(_total: Cents, _people: Positive) -> List[Cents] {
  [_total / _people for _ in 0.._people]
}

test "splits a bill evenly" {
  assert shares(900, 3) == [300, 300, 300]
}

test "one person pays it all" {
  assert shares(1234, 1) == [1234]
}

test "everyone pays, and it adds up" {
  s := shares(1000, 4)
  assert len(s) == 4
  assert sum(s) == 1000
}
`);
    const src = run(dir, ['view', 'main']).out;
    const tests = defs(src, ['test ']);
    const t = out(dir, ['test']);
    const withContract = `/// Split a bill between people. The shares add up to the total.
fn shares(_total: Cents, _people: Positive) -> List[Cents]
  ensures sum(it) == _total {
  [_total / _people for _ in 0.._people]
}
`;
    const e1 = out(dir, ['edit', '-m', 'shares: say what must hold'], withContract);
    const v1 = out(dir, ['verify', 'shares']);
    const fixed = `/// Split a bill between people. The shares add up to the total.
fn shares(_total: Cents, _people: Positive) -> List[Cents]
  ensures sum(it) == _total {
  extra := _total % _people
  [_total / _people + (if i < extra { 1 } else { 0 }) for i in 0.._people]
}
`;
    out(dir, ['edit', '-m', 'shares: spread the remainder'], fixed);
    const v2 = out(dir, ['verify', 'shares']);
    V.shares = { code: defs(src, ['fn shares']), tests, test: t, contract: run(dir, ['view', 'shares', '--level', '2']).out.trim() && withContract.trim(), verify: v1, fixed: fixed.trim(), verify_fixed: v2 };
    if (e1.code) throw new Error('shares contract: ' + e1.out);
  }
  // text in, a tree stored, text out
  {
    const dir = pkg('edits', [join(EX, 'orders.strata')]);
    const sloppy = 'fn line_total(l:Line)->Cents ensures it==l.qty*l.unit_price {l.unit_price*l.qty}';
    const bad = 'fn line_total(l: Line) -> Cents {\n  l.unit_price * l.sku\n}';
    V.edit = {
      sloppy, stored: { ...out(dir, ['edit', '-m', 'line_total: say what it is'], sloppy + '\n'), cmd: 'strata edit -m "line_total: say what it is"' },
      rendered: run(dir, ['view', 'line_total', '--level', '2']).out.trim(),
      bad, refused: { ...out(dir, ['edit'], bad + '\n'), cmd: 'strata edit' },
    };
  }
  // loops and termination, on examples/math.strata
  {
    const dir = pkg('v-math', [join(EX, 'math.strata')]);
    // (`--proofs`: views hide loop invariants by default)
    const src = run(dir, ['view', 'main', '--proofs']).out;
    V.loops = {};
    for (const [k, f] of [['isqrt', 'isqrt'], ['triangle', 'triangle_closed']])
      V.loops[k] = { code: defs(src, [`fn ${f}(`]), verify: out(dir, ['verify', f, '--checks']) };
    // Ackermann's function, its parameters passed by position (`_m`, `_n`)
    const ack = prog('ackermann', `/// Ackermann's function: the pair (_m, _n) goes down on every call,
/// compared in order.
fn ackermann(_m: Natural, _n: Natural) -> Positive {
  if _m == 0 {
    _n + 1
  } else if _n == 0 {
    ackermann(_m - 1, 1)
  } else {
    ackermann(_m - 1, ackermann(_m, _n - 1))
  }
}
`);
    V.loops.ackermann = { code: run(ack, ['view', 'main']).out.trim(), verify: out(ack, ['verify', 'ackermann', '--checks']) };
    // a loop given to `strata edit` without its invariant: the edit searches for one and writes it in
    const input = `/// The integer square root.
fn isqrt(n: Natural) -> Natural
  ensures it * it <= n {
  mut r: Natural = 0
  while (r + 1) * (r + 1) <= n {
    r += 1
  }
  r
}
`;
    V.loops.found = { input: input.trim(), edit: out(pkg('v-found', []), ['edit'], input) };
  }
  emit('verify', V);
}

flush();
rmSync(WORK, { recursive: true, force: true });
