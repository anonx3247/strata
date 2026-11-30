// The presentation. Outputs come from site/data/*.js, recorded by site/build.mjs,
// except those marked illustrative (`illus`): code in the spec's syntax the lab can't run yet. It is a deck of slides: ← → (or space) step through each slide, then on to the next.
// Highlighting, terminal colouring and structural changes live in common.js.
'use strict';
const D = window.STRATA;
const lastStep = snap => snap.changes.all.steps.at(-1).id;
const stepTitled = (snap, t) => snap.changes.all.steps.find(s => s.title === t).id;
const S = t => D.session.find(s => s.title === t);

// ───────────────────────── typing ─────────────────────────
/** Strata code arriving line by line; instant when `fast`. Resolves false if interrupted. */
async function typeCode(el, code, alive, { fast = false, ms = 22, hot = null } = {}) {
  el.innerHTML = '';
  const lines = code.split('\n');
  for (const [i, l] of lines.entries()) {
    if (!alive()) return false;
    const span = document.createElement('span');
    span.className = 'ln' + (hot && hot.test(l) ? ' hot' : '');
    span.innerHTML = hl(l) || ' ';
    if (fast) span.style.animation = 'none';
    el.appendChild(span);
    if (!fast) { if (el.scrollHeight > el.clientHeight) el.scrollTop = el.scrollHeight; await sleep(/^\s*$/.test(l) ? ms * 2 : ms); }
  }
  if (!fast) el.scrollTop = 0;
  return true;
}
/** A command typed into a terminal, then its output; instant when `fast`. */
async function typeTerm(el, s, alive, { fast = false, clear = true } = {}) {
  if (clear) el.innerHTML = '';
  if (fast) { el.insertAdjacentHTML('beforeend', cmdLine(s.cmd) + (s.input ? piped(s.input) : '') + term(s.out)); return true; }
  return typeInto2(el, s, alive);
}
async function typeInto2(body, s, alive) {
  const line = document.createElement('span'); line.className = 'term-line'; line.innerHTML = '<span class="prompt">$</span> <span class="cmd caret"></span>';
  body.appendChild(line);
  const cmd = $('.cmd', line);
  for (const ch of s.cmd) { if (!alive()) return false; cmd.textContent += ch; await sleep(16); }
  cmd.classList.remove('caret');
  if (s.input) { body.insertAdjacentHTML('beforeend', piped(s.input)); await sleep(200); }
  await sleep(220);
  for (const l of s.out.split('\n')) {
    if (!alive()) return false;
    body.insertAdjacentHTML('beforeend', `<span class="term-line ln">${termLine(l)}</span>`);
    body.scrollTop = body.scrollHeight; await sleep(38);
  }
  return true;
}

// ───────────────────────── the deck ─────────────────────────
const slides = $$('.slide');
const B = {}; // what each slide does at each of its steps, by id: (k, {dir, fresh, fast, alive}) => …
let cur = -1, sub = 0, token = 0;
const nSteps = i => +slides[i].dataset.steps || 1;
function go(i, k = 0, dir = 1) {
  i = Math.max(0, Math.min(slides.length - 1, i)); k = Math.max(0, Math.min(nSteps(i) - 1, k));
  const fresh = i !== cur;
  if (fresh && cur >= 0) wipe(dir);
  slides.forEach((s, j) => { s.classList.toggle('now', j === i); s.classList.toggle('past', j < i); });
  cur = i; sub = k;
  const my = ++token, alive = () => my === token;
  // the first slide of a section: its title first, then out of the way
  const section = fresh && dir > 0 && k === 0 ? slides[i].dataset.section : null;
  slides[i].classList.toggle('intro', !!section);
  const run = () => { try { B[slides[i].id]?.(k, { dir, fresh, fast: dir < 0, alive }); } catch (e) { console.error(e); } };
  const sect = $('#sect');
  sect.className = '';
  if (section) {
    $('span', sect).textContent = section; void sect.offsetWidth; sect.className = 'on';
    setTimeout(() => { if (alive()) run(); }, 1500);
  } else run();
  hud();
  history.replaceState(null, '', `#${slides[i].id}${k ? '/' + (k + 1) : ''}`);
  bandsTo(i);
}
const next = () => sub + 1 < nSteps(cur) ? go(cur, sub + 1, 1) : go(cur + 1, 0, 1);
const prev = () => sub > 0 ? go(cur, sub - 1, -1) : cur > 0 && go(cur - 1, nSteps(cur - 1) - 1, -1);
const goTo = id => go(slides.findIndex(s => s.id === id), 0, 1);
function wipe(dir) {
  const w = $('#wipe'); w.className = ''; void w.offsetWidth; w.className = dir < 0 ? 'go back' : 'go';
}
function hud() {
  const s = slides[cur], n = nSteps(cur);
  $('#hud-n').textContent = `${String(cur + 1).padStart(2, '0')} / ${slides.length}`;
  $('#hud-title').textContent = s.dataset.nav;
  $$('#dots button').forEach((b, j) => { b.classList.toggle('on', j === cur); b.classList.toggle('done', j < cur); b.style.setProperty('--p', (sub + 1) / n); });
  $('#hud-sub').innerHTML = n > 1 ? Array.from({ length: n }, (_, j) => `<i class="${j === sub ? 'on' : j < sub ? 'done' : ''}"></i>`).join('') : '';
  $('#hud-prev').disabled = cur === 0 && sub === 0;
  $('#hud-next').disabled = cur === slides.length - 1 && sub === n - 1;
  const total = slides.length;
  $('#progress').style.width = ((cur + (sub + 1) / n) / total) * 100 + '%';
}
$('#dots').innerHTML = slides.map((s, j) => `<button data-j="${j}"><span class="tip">${esc(s.dataset.nav)}</span></button>`).join('');
$('#dots').addEventListener('click', e => { const b = e.target.closest('button'); if (b) go(+b.dataset.j, 0, +b.dataset.j < cur ? -1 : 1); });
$('#hud-prev').onclick = prev; $('#hud-next').onclick = next;
addEventListener('keydown', e => {
  if (e.metaKey || e.ctrlKey || e.altKey || /TEXTAREA|SELECT/.test(e.target.tagName) || (e.target.tagName === 'INPUT' && e.target.type !== 'range')) return;
  const k = e.key;
  if (['ArrowRight', 'ArrowDown', 'PageDown', ' ', 'Enter'].includes(k)) { e.preventDefault(); if (k !== 'Enter' || e.target === document.body) next(); }
  else if (['ArrowLeft', 'ArrowUp', 'PageUp', 'Backspace'].includes(k)) { e.preventDefault(); prev(); }
  else if (k === 'Home') { e.preventDefault(); go(0); }
  else if (k === 'End') { e.preventDefault(); go(slides.length - 1); }
}, true);
// buttons keep focus after a click: let the keys go on driving the deck
addEventListener('click', e => { if (e.target.closest('button')) e.target.closest('button').blur(); });
{ // swipes
  let x0 = null;
  addEventListener('touchstart', e => (x0 = e.touches[0].clientX), { passive: true });
  addEventListener('touchend', e => { if (x0 == null) return; const dx = e.changedTouches[0].clientX - x0; if (Math.abs(dx) > 60) dx < 0 ? next() : prev(); x0 = null; });
}
// a horizontal wheel (trackpad) moves between slides too
{ let last = 0; addEventListener('wheel', e => { if (Math.abs(e.deltaX) < 40 || Math.abs(e.deltaX) < Math.abs(e.deltaY) * 2 || performance.now() - last < 700) return; last = performance.now(); e.deltaX > 0 ? next() : prev(); }, { passive: true }); }

// ───────────────────────── layered bands behind everything, moving with the deck ─────────────────────────
let bandsTo = () => {};
(() => {
  const svg = $('#bands');
  const colors = ['#1a1d2b', '#1d2033', '#22233a', '#2a2540', '#3a2c3c', '#4d3438', '#5e3f33'];
  const W = 1600, paths = colors.map((c, i) => {
    const p = document.createElementNS('http://www.w3.org/2000/svg', 'path');
    p.setAttribute('fill', c); p.setAttribute('opacity', 0.55 + i * 0.05); svg.appendChild(p); return p;
  });
  let t = 0, off = 0, target = 0, rise = 0, riseTo = 0, energy = 0;
  bandsTo = i => { target = i * 1.3; riseTo = i === 0 ? 0 : 230; energy = 1; };
  (function frame() {
    t += 0.0025; off += (target - off) * 0.04; rise += (riseTo - rise) * 0.04; energy *= 0.965;
    paths.forEach((p, i) => {
      const base = 520 + i * 70 + rise * (0.6 + i * 0.12);
      let d = `M0 ${base}`;
      for (let x = 0; x <= W; x += 80) {
        const y = base + Math.sin(x / 260 + t * (1 + i * 0.3) + i + off * (1 + i * .15)) * (18 + i * 4 + energy * 40) + Math.sin(x / 90 + t * 2 + i * 2 + off) * (4 + energy * 10);
        d += ` L${x} ${y.toFixed(1)}`;
      }
      p.setAttribute('d', d + ` L${W} 1000 L0 1000 Z`);
    });
    requestAnimationFrame(frame);
  })();
})();

// ───────────────────────── title ─────────────────────────
$('#title').innerHTML = [...'Strata'].map((c, i) => `<span class="l" style="animation-delay:${0.1 + i * 0.08}s">${c}</span>`).join('');
{
  let typed = false;
  B.hero = async () => {
    if (typed) return; typed = true;
    const el = $('#tagline');
    const parts = [['A language for working with agents.', '']];
    await sleep(800);
    for (const [t, cls] of parts) {
      const span = document.createElement('span'); if (cls) span.className = cls; el.appendChild(span);
      for (const ch of t) { span.textContent += ch; await sleep(ch === ' ' ? 18 : 26); }
    }
    el.classList.add('done');
  };
}

// ───────────────────────── explanations ─────────────────────────
/** Put `html` in `el`, all at once, with the title. */
function say(el, html) { el.innerHTML = html; }
const sayBlock = (el, title, html, fast, who = '') => {
  el.innerHTML = `${who}<h3>${title}</h3><p></p>`;
  say($('p', el), html, fast);
};

const V = D.verify, F = D.features;

// ───────────────────────── how an agent works today (an illustration) ─────────────────────────
{
  const FILES = ['orders/models.py', 'orders/service.py', 'billing/discount.py', 'billing/refund.py', 'billing/legacy.py', 'api/routes.py',
    'api/schemas.py', 'db/repository.py', 'utils/money.py', 'tests/test_orders.py', 'tests/test_discount.py', 'tests/test_refund.py'];
  const rnd = (i, j) => { const x = Math.sin(i * 91.7 + j * 13.3) * 43758.5; return x - Math.floor(x); };
  const box = $('#files');
  box.innerHTML = FILES.map((f, i) => `<div class="file" data-i="${i}"><div class="fname">${f}</div><div class="lines">${Array.from({ length: 15 }, (_, j) => `<i style="width:${18 + rnd(i, j) * 72}%;margin-left:${(rnd(j, i) < .4 ? 1 : 0) * 8}%"></i>`).join('')}</div></div>`).join('') + '<div class="agent" id="agent"><i></i><span>agent</span></div>';
  const file = i => $$('.file', box)[i], bar = (i, j) => $$('.lines i', file(i))[j % 15];
  const agent = $('#agent');
  const moveTo = i => { const f = file(i); agent.style.left = f.offsetLeft + f.offsetWidth / 2 + 'px'; agent.style.top = f.offsetTop + f.offsetHeight * .45 + 'px'; $$('.file', box).forEach(x => x.classList.toggle('here', x === f)); };
  const mark = (i, j, cls) => { const b = bar(i, j); if (b) { b.className = cls; } };
  const reset = () => { $$('.lines i', box).forEach(b => (b.className = '')); $$('.file', box).forEach(f => f.classList.remove('here', 'grow')); $$('.lines i.extra', box).forEach(b => b.remove()); };
  const T = $('#today-term');
  const line = async (cmd, outs, alive, fast, ms = 220) => {
    if (!alive()) return false;
    T.insertAdjacentHTML('beforeend', cmd ? cmdLine(cmd) : '');
    for (const o of outs) { T.insertAdjacentHTML('beforeend', `<span class="term-line ln">${termLine(o)}</span>`); }
    T.scrollTop = T.scrollHeight;
    if (!fast) await sleep(ms);
    return alive();
  };
  const STEPS = [
    { h: 'First, an agent finds its way around.', say: 'It reads and searches files, again and again, to learn where each declaration is and what uses it.',
      async run(a, fast) {
        const steps = [
          ['grep -rn "class Order" .', ['orders/models.py:12: class Order(BaseModel):', 'api/schemas.py:40: class OrderOut(BaseModel):'], [[0, 3], [6, 8]]],
          ['grep -rn "def discount" .', ['billing/discount.py:8: def discount(amount):', 'billing/legacy.py:41: def discount(amount, rate=0.1):'], [[2, 2], [4, 9]]],
          ['cat billing/discount.py', ['(54 lines)'], [[2, 0], [2, 4], [2, 7]]],
          ['grep -rn "discount(" .', ['orders/service.py:88', 'api/routes.py:23', 'billing/refund.py:30', 'tests/test_discount.py:5', 'tests/test_orders.py:61', '5 more…'], [[1, 11], [5, 4], [3, 6], [10, 2], [9, 13]]],
          ['cat orders/service.py', ['(212 lines)'], [[1, 1], [1, 6], [1, 11]]],
        ];
        for (const [cmd, outs, hits] of steps) {
          for (const [f, l] of hits) { moveTo(f); mark(f, l, 'hit'); if (!fast) await sleep(260); if (!a()) return; }
          if (!await line(cmd, outs, a, fast)) return;
        }
      } },
    { h: 'Then it edits lines of text.', say: 'It changes lines in four files, and fixes syntax on the way. The checks run when it thinks of running them.',
      async run(a, fast) {
        const edits = [[2, [3, 4, 5], 'billing/discount.py  +4 −1'], [1, [11, 12], 'orders/service.py  +2 −2'], [5, [4], 'api/routes.py  +1 −1'], [6, [8, 9], 'api/schemas.py  +3 −0']];
        for (const [f, ls, msg] of edits) { moveTo(f); ls.forEach(l => mark(f, l, 'edit')); if (!await line(null, [`edited ${msg}`], a, fast, 380)) return; }
        if (!await line('python -m pytest -q', ['error: IndentationError: unexpected indent (service.py, line 90)'], a, fast, 500)) return;
        moveTo(1); mark(1, 13, 'bad'); if (!fast) await sleep(300);
        mark(1, 13, 'edit'); await line(null, ['edited orders/service.py  +1 −1'], a, fast);
      } },
    { h: 'Then it finds out what broke.', say: 'The change broke code in files it never opened. It reads the errors, searches for the callers, and fixes them one by one.',
      async run(a, fast) {
        if (!await line('mypy . && pytest -q', [], a, fast, 300)) return;
        const errs = [[5, 4], [6, 9], [3, 6], [9, 13], [10, 2], [10, 7], [11, 3], [7, 5], [0, 10], [8, 2], [3, 12], [11, 9]];
        let n = 0;
        for (const [f, l] of errs) { mark(f, l, 'bad'); n += 3; $('#today-count').textContent = `${n} errors`; if (!fast) await sleep(90); if (!a()) return; }
        await line(null, ['error: Missing positional argument "member" in call to "discount"', 'error: Argument 1 has incompatible type "Decimal"', '…', 'Found 37 errors in 9 files'], a, fast, 500);
        $('#today-count').textContent = '37 errors';
        for (const [f, l] of errs.slice(0, 6)) { moveTo(f); if (!fast) await sleep(320); if (!a()) return; mark(f, l, 'edit'); }
        await line('grep -rn "discount(" .', ['11 matches in 8 files'], a, fast);
      } },
    { h: 'And it writes tests.', say: 'Hundreds of them, kept apart from the code they check. An assumption no test covers isn\'t checked at all.',
      async run(a, fast) {
        $('#today-count').textContent = '';
        const names = ['test_discount_zero', 'test_discount_one_euro', 'test_discount_rounding', 'test_discount_negative', 'test_member_discount', 'test_refund_fee', 'test_refund_cancelled', 'test_refund_shipped', 'test_order_total_empty', 'test_order_total_two_lines'];
        let n = 186;
        for (const [k, nm] of names.entries()) {
          const f = 9 + (k % 3); moveTo(f);
          const lines = $('.lines', file(f)); lines.insertAdjacentHTML('beforeend', `<i class="extra edit" style="width:${30 + rnd(k, 3) * 60}%"></i>`);
          n += 3; $('#today-count').textContent = `${n} tests`;
          if (!await line(null, [`+ ${nm}`], a, fast, 160)) return;
        }
        $('#today-count').textContent = '214 tests';
        mark(3, 9, 'bad'); await line(null, ['', '# refund() assumes total >= fee: no test says so'], a, fast);
      } },
    { h: 'Then someone has to review it.', say: 'The diff runs to thousands of lines across dozens of files, and it rarely gets read closely.',
      async run(a, fast) {
        $('#today-count').textContent = '';
        agent.classList.add('away');
        await line('git diff --stat', [], a, fast, 300);
        for (let i = 0; i < FILES.length; i++) {
          for (let j = 0; j < 15; j++) if (rnd(i + 3, j) < .35) mark(i, j, rnd(j, i + 5) < .55 ? 'add' : 'bad');
          if (!fast) await sleep(70); if (!a()) return;
        }
        await line(null, [' 23 files changed, 1842 insertions(+), 967 deletions(-)'], a, fast);
        $('#today-count').textContent = '+1842 −967';
      } },
  ];
  B.today = async (k, { fast, alive }) => {
    const s = STEPS[k];
    $('#today-h').textContent = s.h;
    $('#today-say').innerHTML = '<p></p>'; say($('#today-say p'), s.say, fast);
    agent.classList.remove('away');
    // each step starts from what the earlier ones left, replayed at once
    reset(); T.innerHTML = ''; $('#today-count').textContent = '';
    for (let j = 0; j < k; j++) await STEPS[j].run(() => alive(), true);
    if (!alive()) return;
    T.innerHTML = '';
    await sleep(fast ? 0 : 400);
    await s.run(alive, fast);
  };
}

// ───────────────────────── three ideas ─────────────────────────
{
  const g0 = D.session[0].graph;
  const verify = D.math.verify.split('\n');
  const pick = (re, extra = 0) => { const i = verify.findIndex(l => re.test(l)); return verify.slice(i, i + 1 + extra); };
  const sig = V.contracts.discount.split('\n').filter(l => !l.startsWith('///')).join('\n').replace(/\s*\{[\s\S]*$/, '');
  const ideas = [
    { t: 'Types as contracts', say: 'Types have constraints, and functions have preconditions and postconditions, checked wherever the code is used.',
      code: hl(V.contracts.types.split('\n').slice(0, 2).join('\n') + '\n\n' + sig) },
    { t: 'Proving over testing', say: 'A solver proves each contract for every input, or finds an input that breaks it. A fuzzer checks what it can\'t prove.',
      code: term([...pick(/^✓ factorial/), ...pick(/^~ isqrt/), ...pick(/^✗ next_digit/, 2)].join('\n')) },
    { t: 'The code is the AST', say: 'Code is stored as its syntax tree. Changes, views and checks work on definitions.',
      code: hl(D.orders.levels[0].trimEnd().split('\n').slice(0, 7).join('\n')) },
  ];
  $('#ideas-cards').innerHTML = ideas.map((x, i) => `<div class="idea"><div class="n">0${i + 1}</div><h3>${x.t}</h3><p></p><pre>${x.code}</pre></div>`).join('');
  const fixes = [
    ['views', 'It searches files to find its way', 'a view of just what it needs'],
    ['contracts', 'Hundreds of tests, apart from the code', 'contracts, proven or fuzzed'],
    ['travel', 'A change breaks code far away', 'changes follow the graph'],
    ['diffs', 'Diffs too long to read', 'changes you can read'],
  ];
  $('#ideas-fixes').innerHTML = fixes.map(([to, p, f], i) => `<button data-to="${to}" style="--i:${i}"><span class="p">${p}</span><span class="f">→ ${f}</span></button>`).join('');
  $('#ideas-fixes').addEventListener('click', e => { const b = e.target.closest('button'); if (b) goTo(b.dataset.to); });
  B.ideas = (k, { fast }) => {
    $$('#ideas .idea').forEach((c, j) => {
      const was = c.classList.contains('in');
      c.classList.toggle('in', j <= k); c.classList.toggle('cur', j === k && k < 3);
      if (j <= k && (!was || fast)) say($('p', c), ideas[j].say, fast || j < k);
    });
    $('#ideas-fixes').classList.toggle('in', k === 3);
  };
}

// ───────────────────────── slides with the explanation beside the code ─────────────────────────
/** The explanation on the side; the code and what the tools said beside it. */
function feature(id, { kicker, title, steps }) {
  const el = $('#' + id);
  el.innerHTML = `<div class="split"><div class="col side-text"><div class="kicker fx">${kicker}</div><h2 class="fx small"></h2><div class="say"></div></div>
    <div class="col"><div class="pane code-pane fx"><div class="bar"><span class="dots"><i></i><i></i><i></i></span><span class="title"></span></div><div class="body"></div></div><div class="outs"></div></div></div>`;
  let shown = null;
  B[id] = async (k, { fast, alive }) => {
    const s = steps[k];
    $('h2', el).textContent = s.title || title;
    const sy = $('.say', el);
    sy.innerHTML = '<p class="lede"></p>';
    say($('p', sy), s.say, fast);
    $('.code-pane .title', el).textContent = s.file;
    let typed = Promise.resolve();
    if (shown !== s.code || fast) { shown = s.code; typed = typeCode($('.code-pane .body', el), s.code, alive, { fast, ms: 20, hot: s.hot }); }
    else $$('.code-pane .body .ln', el).forEach(l => l.classList.toggle('hot', !!s.hot && s.hot.test(l.textContent)));
    const outs = $('.outs', el); outs.innerHTML = '';
    await typed;
    for (const o of s.outs || []) {
      if (!alive()) return;
      outs.insertAdjacentHTML('beforeend', `<div class="pane term ${o.code ? 'bad' : ''}"><div class="bar"><span class="dots"><i></i><i></i><i></i></span><span class="title">${esc(s.where || '~')}</span>${o.illus ? '<span class="count illus" title="written by hand: the current compiler does not run this syntax yet">illustrative</span>' : ''}${o.code ? `<span class="count bad">exit ${o.code}</span>` : ''}</div><div class="body wrap"></div></div>`);
      const body = $$('.outs .body', el).at(-1);
      if (fast) { typeTerm(body, o, alive, { fast: true }); continue; }
      await sleep(200);
      await typeTerm(body, o, alive);
      if (o.code && alive()) body.closest('.pane').classList.add('shake');
    }
  };
}

/** Hand-written output, for code in the spec's syntax that the current compiler doesn't run yet. */
const illus = (cmd, out, code = 0) => ({ cmd, out, code, illus: true });

feature('contracts', {
  kicker: 'Types as contracts', title: 'Constraints on types.',
  steps: [
    { file: 'contracts', code: V.contracts.types, hot: /where/,
      say: 'A type can have a constraint. <code>Cents</code> is never negative, and a <code>Percent</code> stays between 0 and 100. It is checked wherever a value of the type is made.' },
    { title: 'Preconditions and postconditions.', file: 'contracts', code: V.contracts.discount, hot: /requires|ensures/,
      say: '<code>requires</code> is what every caller must guarantee. <code>ensures</code> is what holds for the result, <code>it</code>.' },
    { title: 'The solver checks both sides.', file: 'contracts', code: V.contracts.callers, hot: /discount\(/, where: '~/contracts', outs: [V.contracts.verify],
      say: '<code>strata verify</code> proves that <code>discount</code> keeps its promise for every input, and checks every call against its precondition. <code>sale</code> can pass 0, and the solver says so.' },
  ],
});

const LEDGER = `/// Accounts holding money, in memory or in a database.
trait Ledger {
  fn balance(self, _id: AccountId) -> Cents

  fn deposit(mut self, _id: AccountId, amount: Cents)
    ensures self.balance(_id) == old self.balance(_id) + amount

  /// Takes money out, if there is enough.
  fn withdraw(mut self, _id: AccountId, amount: Cents) -> Result[(), Overdrawn]
    ensures if amount <= old self.balance(_id) {
      it is Ok && self.balance(_id) == old self.balance(_id) - amount
    } else {
      it is Err && self.balance(_id) == old self.balance(_id)
    }
}`;
feature('behaviour', {
  kicker: 'Contracts on behaviour', title: 'A trait says what its methods do.',
  steps: [
    { file: 'bank', code: LEDGER, hot: /^\s*ensures|old /,
      say: '<code>Ledger</code> is any place accounts are kept. Each method says what it does, with <code>old</code> for a value before the call. Every implementation must keep these contracts.' },
    { title: 'Laws say how operations combine.', file: 'bank', where: '~/bank',
      code: `/// Depositing then withdrawing the same amount gives the balance back.
law deposit_then_withdraw(ledger: Ledger, id: AccountId, amount: Cents)
  holds {
    mut after := ledger
    mut after.deposit(id, amount)
    _ := mut after.withdraw(id, amount)
    after.balance(id) == ledger.balance(id)
  }`, hot: /^law|holds/,
      outs: [illus('strata verify deposit_then_withdraw', '✓ deposit_then_withdraw    proven (from Ledger\'s contracts)')],
      say: 'A law is a statement about several calls. This one is proven from <code>Ledger</code>\'s contracts alone, so it holds for every backend.' },
    { title: 'A backend that breaks the contract is caught.', file: 'bank', where: '~/bank',
      code: `type Memory = { accounts: Dict[AccountId, Cents] }

impl Ledger for Memory {
  fn balance(self, _id: AccountId) -> Cents {
    self.accounts.get(_id) or 0
  }

  fn deposit(mut self, _id: AccountId, amount: Cents) {
    mut self.accounts[_id] = amount
  }
  …
}`, hot: /mut self.accounts\[_id\] = amount/,
      outs: [illus('strata verify Memory', `✗ Memory.deposit           ensures violated (found by the solver)
    input:   self.accounts = {"a": 100}, _id = "a", amount = 50
    ensures self.balance(_id) == old self.balance(_id) + amount
    balance after: 50, expected 150`, 1)],
      say: 'This <code>deposit</code> replaces the balance instead of adding to it. It type-checks. <code>verify</code> finds an input that breaks the contract.' },
  ],
});
feature('loops', {
  kicker: 'Loops and termination', title: 'Recursion, and whether it ends.',
  steps: [
    { file: 'examples/math.strata', code: V.loops.ackermann.code, hot: /ackermann\(/, where: '~/math', outs: [V.loops.ackermann.verify],
      say: '<code>verify</code> also checks that functions end. For Ackermann\'s function, the pair <code>(m, n)</code> goes down on every call.' },
    { title: 'Loop invariants are found.', file: 'piped into strata edit', code: V.loops.found.input, hot: /^\s*while/, where: '~/math', outs: [V.loops.found.edit],
      say: 'The postcondition of <code>isqrt</code> needs a fact that holds on every pass of the loop. <code>strata edit</code> searches for one, finds <code>r * r &lt;= n</code>, and writes it into the code.' },
    { title: 'Then the loop is proven.', file: 'examples/math.strata', code: V.loops.isqrt.code, hot: /^\s*(invariant|ensures)/, where: '~/math', outs: [V.loops.isqrt.verify],
      say: 'With the invariant, the contract is proven, and so is the end of the loop: its bound goes down on every pass.' },
    { title: 'An invariant can be written by hand.', file: 'examples/math.strata', code: V.loops.triangle.code, hot: /^\s*(invariant|ensures)/, where: '~/math', outs: [V.loops.triangle.verify],
      say: 'The search doesn\'t find a sum\'s closed form. An <code>invariant</code> clause states it, and <code>verify</code> proves it.' },
  ],
});
feature('shares', {
  kicker: 'Proving over testing', title: 'Three tests that pass.',
  steps: [
    { file: 'shares', code: V.shares.code + '\n\n' + V.shares.tests, hot: /^test/, where: '~/shares', outs: [{ ...V.shares.test, illus: true }],
      say: 'A function that splits a bill, and three tests. All three pass.' },
    { title: 'The tests as one contract.', file: 'shares', code: V.shares.contract, hot: /ensures/, where: '~/shares', outs: [V.shares.verify],
      say: 'The tests meant: the shares add up to the total. As a contract, it covers every bill, and <code>verify</code> finds one where 6 cents disappear.' },
    { title: 'Fuzzing where the solver can\'t prove.', file: 'shares', code: V.shares.fixed, hot: /extra/, where: '~/shares', outs: [V.shares.verify_fixed],
      say: 'Fixed. The solver can\'t prove a sum over a list yet, and says so. The fuzzer then checks the contract on 200 random inputs.' },
  ],
});

feature('proofs', {
  kicker: 'Proving over testing', title: 'Complex proofs are written out; simple ones are found.',
  steps: [
    { file: 'trees', where: '~/trees',
      code: `type Tree =
  | Leaf
  | Node { left: Tree, value: s64, right: Tree }

/// Mirroring twice gives the tree back.
law mirror_twice(t: Tree)
  holds mirror(mirror(t)) == t
  by {
    match t {
      Leaf => simplify,
      Node { left, right, .. } => {
        mirror_twice(left)
        mirror_twice(right)
        simplify
      },
    }
  }

/// Only a leaf mirrors to a leaf.
law mirror_is_leaf(t: Tree)
  requires mirror(t) == Leaf
  holds t == Leaf
  by auto`, hot: /^law|by \{|by auto|mirror_twice\((left|right)\)/,
      outs: [illus('strata verify mirror_twice mirror_is_leaf', `✓ mirror_twice             proven (written proof)
✓ mirror_is_leaf           proven (auto)`)],
      say: 'The first law needs induction, which the solver doesn\'t do. Its proof is written out: split the tree with <code>match</code>, and use the law on both subtrees. The second needs no induction, and <code>by auto</code> finds its proof.' },
  ],
});

// ───────────────────────── the verifier's verdicts, on math.strata ─────────────────────────
{
  const G = D.math.graph, graph = new Graph($('#math-graph'));
  const lines = D.math.verify.split('\n');
  const verdictOf = l => { const m = l.match(/^([✓✗~≈○])\s+(\S+)/); return m && { mark: m[1], name: m[2] }; };
  const cex = {};
  for (const d of G) if (d.verdict === 'counterexample') cex[d.name] = `${esc(d.name)}(${(d.args || []).map(a => esc(typeof a === 'string' ? a : JSON.stringify(a))).join(', ')}) → ${esc((d.message || '').replace(/\s*\(stack:.*$/, ''))}`;
  B.verdicts = async (k, { fast, alive }) => {
    const el = $('#math-verify');
    if (k === 1) {
      say($('#verdicts-say'), 'No test was written for <code>next_digit</code> or <code>average</code>. Their contracts were enough to find the input that breaks each.', fast);
      graph.set(G, { cex, fast });
      el.innerHTML = term(D.math.verify);
      return;
    }
    say($('#verdicts-say'), '<span class="o-ok">✓ proven</span> for every input, <span class="o-warn">~ fuzzed</span> where the solver couldn\'t prove it, <span class="o-bad">✗ refuted</span> with the input that breaks it.', fast);
    if (fast) { graph.set(G, { fast }); el.innerHTML = term(D.math.verify); return; }
    const seen = new Set();
    graph.set(G.map(d => ({ ...d, verdict: null })), { fast: true });
    el.innerHTML = '';
    await sleep(500);
    for (const l of lines) {
      if (!alive()) return;
      el.insertAdjacentHTML('beforeend', `<span class="term-line ln">${termLine(l)}</span>`); el.scrollTop = el.scrollHeight;
      const v = verdictOf(l);
      if (v && G.some(d => d.name === v.name)) {
        seen.add(v.name);
        graph.set(G.map(d => seen.has(d.name) ? d : { ...d, verdict: null }), { changed: new Set([v.name]), fast: true });
        await sleep(130);
      } else await sleep(30);
    }
  };
}

feature('capabilities', {
  kicker: 'Side effects', title: 'Capabilities.',
  steps: [
    { file: 'wc', code: `use std.io.{Console, IoError}
use std.fs.Files
use std.process.Process

fn main(cap console: Console, cap files: Files, cap process: Process) -> Result[(), IoError] {
  for path in process.arguments() {
    text := files.read(path)!
    report(cap console, path, lines: count_lines(text))
  }
}

/// Can print, and nothing else.
fn report(cap console: Console, path: String, lines: Natural) {
  console.print(f"{path}: {lines} lines")
}

/// No capability: it can't reach the outside world.
fn count_lines(_text: String) -> Natural {
  _text.lines().len()
}`, hot: /\bcap\b/,
      say: 'The terminal, files and the network are reached only through capabilities. The runtime gives them to <code>main</code>, which passes them on, marked <code>cap</code> in signatures and calls. A function with none is pure, and a test can give it mocks.' },
  ],
});

// ───────────────────────── text → tokens → tree → graph ─────────────────────────
/** Strata's tokens, for the animations (comments and spaces are kept as such, to be dropped). */
function tokenize(src) {
  const re = /(\n)|([ \t]+)|(\/\/[^\n]*)|("(?:[^"\\]|\\.)*")|(\d+)|([A-Za-z_][A-Za-z0-9_]*)|(->|==|!=|>=|<=|&&|\|\||=>|:=)|([^\s])/g;
  const out = []; let m;
  while ((m = re.exec(src))) {
    const t = m[0];
    out.push({ t, kind: m[1] ? 'nl' : m[2] ? 'ws' : m[3] ? 'c' : m[4] ? 's' : m[5] ? 'nm' : m[6] ? (KW.has(t) ? 'k' : /^[A-Z]/.test(t) ? 't' : 'f') : 'p' });
  }
  return out;
}
/** A small parser for the definitions the slides animate: types, and functions with contracts and one expression. */
function parseDefs(src) {
  const toks = tokenize(src).filter(x => !['nl', 'ws', 'c'].includes(x.kind)).map(x => x.t);
  let i = 0;
  const peek = () => toks[i], next = () => toks[i++], eat = t => { if (toks[i] !== t) throw new Error(`expected ${t} at ${toks[i]}`); i++; };
  const N = (t, k, c = []) => ({ t, k, c });
  const type = () => { const n = next(); if (peek() === '[') { next(); const a = [type()]; while (peek() === ',') { next(); a.push(type()); } eat(']'); return N(n, 'type', a); } return N(n, 'type'); };
  const PREC = [['||'], ['&&'], ['==', '!=', '<', '<=', '>', '>='], ['+', '-'], ['*', '/', '%']];
  const args = () => { const a = []; while (peek() !== ')') { a.push(expr()); if (peek() === ',') next(); } eat(')'); return a; };
  const primary = () => { const t = next(); if (t === '(') { const e = expr(); eat(')'); return e; } return N(t, /^\d/.test(t) ? 'num' : t === 'it' ? 'kw' : 'id'); };
  const postfix = () => {
    let e = primary();
    for (;;) {
      if (peek() === '.') { next(); const f = next(); if (peek() === '(') { next(); e = N(`.${f}()`, 'call', [e, ...args()]); } else e = N(`.${f}`, 'field', [e]); }
      else if (peek() === '(') { next(); e = N(`${e.t}()`, 'call', args()); }
      else return e;
    }
  };
  const expr = (lv = 0) => { if (lv === PREC.length) return postfix(); let l = expr(lv + 1); while (PREC[lv].includes(peek())) { const op = next(); l = N(op, 'op', [l, expr(lv + 1)]); } return l; };
  const fn = () => {
    eat('fn'); const name = next(); eat('(');
    const kids = [];
    while (peek() !== ')') { const p = next(); eat(':'); kids.push(N(p, 'param', [type()])); if (peek() === ',') next(); }
    eat(')'); eat('->'); kids.push(N('→', 'result', [type()]));
    while (peek() === 'requires' || peek() === 'ensures') { const k = next(); kids.push(N(k, 'contract', [expr()])); }
    eat('{'); kids.push(N('body', 'body', [expr()])); eat('}');
    return N(`fn ${name}`, 'def', kids);
  };
  const typeDecl = () => {
    eat('type'); const name = next(); eat('=');
    if (peek() === '{') { next(); const fs = []; while (peek() !== '}') { const f = next(); eat(':'); fs.push(N(f, 'param', [type()])); if (peek() === ',') next(); } eat('}'); return N(`type ${name}`, 'def', fs); }
    const kids = [type()]; if (peek() === 'where') { next(); kids.push(N('where', 'contract', [expr()])); }
    return N(`type ${name}`, 'def', kids);
  };
  const defs = [];
  while (i < toks.length) defs.push(peek() === 'fn' ? fn() : typeDecl());
  return defs;
}
/** Source as tokens, laid out as the text was: `chips` turns them into separate tokens, without the spaces. */
function showTokens(el, src) {
  el.innerHTML = tokenize(src).map((x, i) => x.kind === 'nl' ? '<br>' : `<span class="tok ${x.kind}" style="--i:${i}">${esc(x.t)}</span>`).join('');
}
/** A syntax tree drawn top-down, growing from the root. */
function drawTree(el, roots, fast) {
  el.innerHTML = '<svg></svg>';
  const all = []; let leaf = 0;
  const lay = (n, d) => { const kids = n.c.map(c => lay(c, d + 1)); const x = kids.length ? (kids[0].x + kids.at(-1).x) / 2 : leaf++; const me = { n, d, x, kids }; all.push(me); return me; };
  for (const r of roots) { lay(r, 0); leaf += .5; }
  const depth = Math.max(...all.map(m => m.d)) + 1, W = el.clientWidth, H = el.clientHeight;
  const X = x => 50 + (x + .5) / (leaf + .5) * (W - 100), Y = d => 50 + d * Math.min(90, (H - 100) / Math.max(1, depth - 1));
  const delay = m => fast ? 0 : m.d * 160 + m.x * 25;
  el.firstChild.setAttribute('viewBox', `0 0 ${W} ${H}`);
  el.firstChild.innerHTML = all.flatMap(m => m.kids.map(c => `<path d="M${X(m.x)} ${Y(m.d) + 12} C${X(m.x)} ${(Y(m.d) + Y(c.d)) / 2}, ${X(c.x)} ${(Y(m.d) + Y(c.d)) / 2}, ${X(c.x)} ${Y(c.d) - 12}" style="animation-delay:${delay(c)}ms"/>`)).join('');
  el.insertAdjacentHTML('beforeend', all.map(m => `<div class="tnode k-${m.n.k}" style="left:${X(m.x)}px;top:${Y(m.d)}px;animation-delay:${delay(m)}ms">${esc(m.n.t)}</div>`).join(''));
}
{
  const g0 = D.session[0].graph, txt = n => g0.find(d => d.name === n).text;
  const names = ['Cents', 'Quantity', 'Line', 'line_total', 'total'];
  const src = names.slice(2).map(txt).join('\n\n');
  const decls = g0.filter(d => names.includes(d.name)).map(d => ({ ...d, verdict: null, holes: 0 }));
  const stage = $('#astage'), graph = new Graph($('#ast-graph'), { legend: false });
  const show = layer => stage.dataset.show = layer;
  const STEPS = [
    { h: 'Code is written as text.', say: 'A small part of an order system: a type for a line of an order, and two functions over it.' },
    { h: 'A compiler reads it as tokens.', say: 'Names, keywords and symbols. Spaces and layout are dropped.' },
    { h: 'Then it builds a tree.', say: '<code>line_total</code> becomes a function with a parameter, a result type, a contract, and a body.' },
    { h: 'The trees link up into a graph.', say: 'Names refer to other definitions: <code>line_total</code> uses <code>Line</code> and <code>Cents</code>, and <code>total</code> uses <code>line_total</code>.' },
    { h: 'Running the program walks the graph.', say: '<code>total</code> calls <code>line_total</code> once per line, and the results come back up.' },
  ];
  B.ast = async (k, { fast, alive }) => {
    const s = STEPS[k];
    $('#ast-h').textContent = s.h;
    $('#ast-say').innerHTML = '<p></p>'; say($('#ast-say p'), s.say, fast);
    $('#ast-code').classList.toggle('wrap', k === 4);
    $('#ast-illus').hidden = k !== 4;
    if (k === 4) { $('#ast-title').textContent = '$ strata run total … --trace'; $('#ast-code').innerHTML = ''; typeTerm($('#ast-code'), { cmd: D.orders.traceCmd, out: D.orders.trace }, alive, { fast }); }
    else { $('#ast-title').textContent = 'orders.strata'; $('#ast-code').innerHTML = hl(src); }
    if (k <= 1) {
      show('tokens');
      const el = $('#ast-tokens');
      if (k === 0 || !el.children.length) showTokens(el, src);
      el.classList.toggle('chips', k === 1);
      return;
    }
    if (k === 2) { show('tree'); await sleep(fast ? 0 : 50); drawTree($('#ast-tree'), parseDefs(txt('line_total')), fast); return; }
    show('graph');
    if (k === 3) {
      if (fast) { graph.set(decls, { statuses: false, fast }); return; }
      graph.set([], { layout: decls });
      for (const n of ['Cents', 'Quantity', 'Line', 'line_total', 'total']) { await sleep(450); if (!alive()) return; graph.set(decls.filter(d => names.slice(0, names.indexOf(n) + 1).includes(d.name)), { layout: decls, statuses: false, changed: new Set([n]) }); }
      return;
    }
    graph.set(decls, { statuses: false, fast: true });
    const walk = ['total', 'line_total', 'Line', 'line_total', 'total', 'line_total', 'Line', 'line_total', 'total'];
    while (alive()) {
      for (let j = 0; j < walk.length && alive(); j++) {
        graph.set(decls, { statuses: false, focus: walk[j], lit: new Set(j && walk[j - 1] !== walk[j] ? [walk[j]] : []), fast: true });
        await sleep(650);
      }
      await sleep(900);
    }
  };
}

// ───────────────────────── Strata stores the graph ─────────────────────────
{
  const g0 = D.session[0].graph, graph = new Graph($('#tree-graph'));
  const at = graph.layout(g0);
  const order = [...g0].sort((a, b) => at.get(a.name).x - at.get(b.name).x || at.get(a.name).y - at.get(b.name).y);
  B.tree = async (k, { fast, alive }) => {
    const code = $('#tree-code');
    $('#tree-say').innerHTML = '<p></p>';
    say($('#tree-say p'), 'Strata keeps each definition as its tree, with a hash, and the links between them. Each definition here takes its place next to what it uses. Text is printed from the trees when someone reads it. Click a definition to see its code.', fast);
    ready = false;
    if (fast) { graph.set(g0, { statuses: false, fast }); code.innerHTML = hl(order.at(-1).text); ready = true; return; }
    graph.set([], { layout: g0 }); code.innerHTML = '';
    const shown = [];
    for (const d of order) {
      if (!alive()) return;
      // one definition at a time: the one taking its place in the graph
      code.innerHTML = ''; const el = document.createElement('div'); code.appendChild(el);
      for (const l of d.text.split('\n')) {
        if (!alive()) return;
        el.insertAdjacentHTML('beforeend', `<span class="ln">${hl(l) || ' '}</span>`);
        code.scrollTop = code.scrollHeight; await sleep(16);
      }
      shown.push(d);
      graph.set(shown, { layout: g0, statuses: false, changed: new Set([d.name]) });
      await sleep(60);
    }
    ready = true;
  };
  // once every definition is placed, a click on one shows its code
  let ready = false;
  $('#tree-graph').addEventListener('click', e => {
    const el = e.target.closest('.gnode');
    if (!ready || !el) return;
    const name = [...graph.nodes].find(([, x]) => x === el)?.[0], d = g0.find(x => x.name === name);
    if (!d) return;
    $('#tree-code').innerHTML = hl(d.text);
    graph.set(g0, { layout: g0, statuses: false, focus: name, fast: true });
  });
}

// ───────────────────────── structural changes ─────────────────────────
{
  const R = D.rename, renameV = S('A rename is one change'), fill = S('It fills them, and closes the change'), fix = S('It fixes it, and proves it');
  const C = D.contract;
  const big = diffCount(R.diff);
  // each step: the line diffs and the structural changes it shows, side by side
  const ch = (snap, step) => ({ linediff: snap === R ? R.diff : snap.linediff, change: snap.changes[step], title: snap.changes.all.steps.find(s => s.id === step).title });
  const cases = [
    { tab: 0, parts: [ch(R, R.step), ch(renameV, lastStep(renameV))], h: 'Renames.',
      say: `<code>strata rename Task Job</code> renamed a type, and the ${R.updated} definitions that use it followed; <code>strata rename Shipped Sent</code> renamed a variant. As text, ${big + diffCount(renameV.linediff)} changed lines. As changes, two.` },
    { tab: 1, parts: [{ ...ch(C, stepTitled(C, 'discount: members')), linediff: C.paramDiff }, { ...ch(fill, stepTitled(fill, 'coupons')), linediff: D.orders.couponsDiff }], h: 'New parameters.',
      say: `<code>discount</code> takes a new <code>member</code> flag, and <code>total</code> takes a coupon and uses it. Each change shows the new signature and the changed lines; the callers that followed are listed by name.` },
  ];
  $('#diff-tabs').innerHTML = ['Renames', 'New parameters'].map((t, i) => `<button data-i="${i}">${t}</button>`).join('');
  $('#diff-tabs').addEventListener('click', e => { const b = e.target.closest('button'); if (b) { const k = cases.findIndex(c => c.tab === +b.dataset.i) + 1; go(cur, k, k < sub ? -1 : 1); } });
  const count = async (el, n, unit, alive, ms = 260) => { for (let i = 0; i <= n; i++) { if (!alive()) return; el.textContent = `${i} ${unit}${i === 1 ? '' : 's'}`; await sleep(Math.max(12, ms / n)); } };
  const flip = el => { el.classList.remove('flip'); void el.offsetWidth; el.classList.add('flip'); };
  $('#big-body').innerHTML = diffHtml(R.diff);
  B.diffs = async (k, { fast, alive }) => {
    $('#diffs').classList.toggle('big', k === 0);
    if (k === 0) {
      $('#diff-h').textContent = 'Here is a diff. What happened?'; flip($('#diff-h'));
      say($('#diff-say'), `A change to <code>examples/tasks</code>, as <code>git diff</code> shows it: ${big} changed lines over ${["no", "one", "two", "three", "four", "five"][R.modules] ?? R.modules} modules.`, fast);
      const body = $('#big-body');
      body.scrollTop = 0;
      count($('#big-count'), big, 'line', alive, 1600).then(() => alive() && ($('#big-count').textContent = `${big} lines changed`));
      await sleep(fast ? 200 : 700);
      while (alive()) {
        body.scrollTop += 9;
        if (body.scrollTop + body.clientHeight >= body.scrollHeight - 1) { await sleep(900); if (!alive()) return; body.scrollTop = 0; await sleep(400); }
        await new Promise(requestAnimationFrame);
      }
      return;
    }
    const c = cases[k - 1];
    $('#diff-h').textContent = c.h; flip($('#diff-h'));
    say($('#diff-say'), c.say, fast);
    $$('#diff-tabs button').forEach((b, j) => b.classList.toggle('on', j === c.tab));
    const sts = c.parts.map(p => structural(p.change));
    const n = c.parts.reduce((t, p) => t + diffCount(p.linediff), 0), st = { count: sts.reduce((t, s) => t + s.count, 0) };
    const sep = (p, j) => c.parts.length > 1 ? `<div class="part-title">${j + 1}. ${esc(p.title)}</div>` : '';
    $('#ld-body').innerHTML = c.parts.map((p, j) => sep(p, j) + diffHtml(p.linediff)).join('<br>');
    $('#sd-body').innerHTML = sts.map((s, j) => sep(c.parts[j], j) + s.html).join('');
    for (const id of ['#ld-body', '#sd-body']) flip($(id));
    $('#ld-count').textContent = `${n} line${n === 1 ? '' : 's'} changed`;
    $('#sd-count').textContent = `${st.count} change${st.count > 1 ? 's' : ''}`;
    $('#sd-title').textContent = `strata diff · ${c.parts.map(p => p.title).join(', ')}`;
    if (fast) { $('#ld-n').textContent = `${n} lines`; $('#sd-n').textContent = `${st.count} change${st.count > 1 ? 's' : ''}`; }
    else { count($('#ld-n'), n, 'line', alive); count($('#sd-n'), st.count, 'change', alive); }
  };
}


// ───────────────────────── merge ─────────────────────────
{
  const M = D.orders.merge;
  $('#lanes').innerHTML = `<svg viewBox="0 0 1200 190" preserveAspectRatio="xMidYMid meet">
    <text class="lane-label" x="0" y="54">main</text><text class="lane-label" x="0" y="144">agent-b</text>
    <path d="M90 50 L1130 50" stroke="#8ea2ff" stroke-width="2.5" fill="none" class="draw" data-k="0"/>
    <path d="M250 50 C 330 50, 330 140, 410 140 L 820 140" stroke="#63e6be" stroke-width="2.5" fill="none" class="draw" data-k="1"/>
    <path d="M820 140 C 900 140, 900 50, 980 50" stroke="#63e6be" stroke-width="2.5" fill="none" class="draw" data-k="2"/>
    <g class="commit anim" data-k="0"><circle cx="250" cy="50" r="9" stroke="#8ea2ff"/><text x="232" y="28">shared</text></g>
    <g class="commit anim" data-k="0"><circle cx="600" cy="50" r="9" stroke="#8ea2ff"/><text x="520" y="28">A: rename line_total → line_cost</text></g>
    <g class="commit anim" data-k="1"><circle cx="600" cy="140" r="9" stroke="#63e6be"/><text x="520" y="174">B: rewrite line_total's body</text></g>
    <g class="commit anim" data-k="2"><circle cx="980" cy="50" r="12" stroke="#5fd07a" style="fill:#5fd07a33"/><text x="935" y="28" style="fill:#5fd07a">✓ merged, checked</text></g>
  </svg>`;
  const SAY = [
    'Every change is checked before it is stored, so no agent leaves the codebase broken for the others. Agent A renames <code>line_total</code> on <code>main</code>.',
    'Agent B rewrites the body of <code>line_total</code> on its branch. As text, the two changes touch the same lines: a merge conflict.',
    'Strata merges definition by definition. It applies A\'s rename to B\'s code, and checks the result before committing it.',
  ];
  B.merge = async (k, { fast, alive }) => {
    say($('#merge-say'), SAY[k], fast);
    $$('#lanes [data-k]').forEach(e => e.classList.toggle('in', +e.dataset.k <= k));
    $$('#merge .three .pane').forEach(p => p.classList.toggle('in', +p.dataset.k <= k));
    const panes = [['#m-a', { cmd: M.a.cmd, out: M.a.out }], ['#m-b', { cmd: M.b.cmd, input: M.b.input, out: M.b.out }], ['#m-sync', { cmd: 'strata sync main', out: M.sync }]];
    for (const [j, [id, s]] of panes.entries()) {
      if (j > k) { $(id).innerHTML = ''; continue; }
      if (j < k || fast) { $(id).innerHTML = cmdLine(s.cmd) + (s.input ? piped(s.input) : '') + term(s.out); continue; }
      await typeTerm($(id), s, alive);
    }
    if (k === 2 && alive()) $('#m-sync').insertAdjacentHTML('beforeend', `<span class="term-line o-dim">\n// the merged result</span>` + hl(M.result));
  };
}


// ───────────────────────── changes follow the graph ─────────────────────────
{
  const C = D.contract, graph = new Graph($('#travel-graph'));
  const every = [...new Map(C.steps.flatMap(s => s.graph).map(d => [d.name, d])).values()];
  const tighten = C.steps.find(s => s.title === 'Tighten discount’s contract');
  B.travel = async (k, { fast, alive }) => {
    const card = $('#travel-code'), stamp = $('#travel-stamp');
    stamp.className = 'stamp';
    if (k === 0) {
      sayBlock($('#travel-say'), 'What happens when contracts change?',
        '<code>discount</code> is about to require a price of at least 1.00. Every caller that passes less breaks. In text files, finding them means searching. In Strata, the edit follows the graph.', fast, '<div class="who you"><i></i>the problem</div>');
      graph.set(C.steps[0].graph, { layout: every, focus: 'discount', fast });
      card.classList.remove('on');
      $('#travel-term-title').textContent = 'git diff';
      $('#travel-term').innerHTML = diffHtml(tighten.linediff);
      return;
    }
    const s = C.steps[k - 1], before = C.steps[k - 2]?.graph;
    sayBlock($('#travel-say'), esc(s.title), md(s.say), fast, `<div class="who"><i></i>step ${k} of ${C.steps.length}</div>`);
    const cex = {};
    for (const d of s.graph) if (d.verdict === 'counterexample') cex[d.name] = `${esc(d.name)}(${(d.args || []).map(a => esc(typeof a === 'string' ? a : JSON.stringify(a))).join(', ')}): ${esc((d.message || '').replace(/\s*\(stack:.*$/, ''))}`;
    const changed = before ? changedBetween(before, s.graph) : new Set(['checkout']);
    graph.set(s.graph, { layout: every, changed, lit: before ? ifaceChanged(before, s.graph) : new Set(), cex, fast });
    $('#travel-term-title').textContent = '~/shop';
    card.classList.toggle('on', !!s.input);
    const typing = s.input ? typeCode($('.body', card), s.input, alive, { fast, ms: 18 }) : null;
    await typeTerm($('#travel-term'), { ...s, input: null }, alive, { fast });
    await typing;
    if (s.input && alive()) { await sleep(fast ? 0 : 1600); if (alive()) card.classList.remove('on'); }
  };
}

// ───────────────────────── only what it needs ─────────────────────────
{
  const g0 = D.session[0].graph, L = D.orders.levels, graph = new Graph($('#views-graph'));
  const all = g0.map(d => d.text).join('\n\n');
  const STEPS = [
    { h: 'Code is large.', say: 'Even this small codebase has twenty definitions. An agent working on order lines needs <code>Line</code>, what it uses, and what uses it.',
      title: 'orders.strata', text: all },
    { h: 'So it asks for a slice.', say: '<code>strata view slice:Line</code> renders that part of the graph. Level 0 is a map: one line per definition, with what it uses and its status.', title: '$ strata view slice:Line --level 0', text: L[0], focus: 'Line' },
    { h: 'At the detail it needs.', say: 'Level 1 shows interfaces: signatures and contracts, without bodies. That is usually all an agent needs to read. Level 2 is the source.', title: '$ strata view slice:Line --level 1', text: L[1], focus: 'Line' },
  ];
  B.views = (k, { fast, alive }) => {
    const s = STEPS[k];
    $('#views-h').textContent = s.h;
    $('#views-say').innerHTML = '<p></p>'; say($('#views-say p'), s.say, fast);
    $('#views-title').textContent = s.title;
    $('#views-code').classList.toggle('cut', k === 0);
    $('#views-count').textContent = `${s.text.trimEnd().split('\n').length} lines`;
    graph.set(g0, { statuses: k > 0, focus: s.focus || null, fast });
    return typeCode($('#views-code'), s.text.trimEnd(), alive, { fast, ms: k ? 10 : 3 });
  };
}

// ───────────────────────── editing with text ─────────────────────────
{
  const E = V.edit, g0 = D.session[0].graph, graph = new Graph($('#edit-graph'));
  const stage = $('#estage'), show = layer => stage.dataset.show = layer;
  const STEPS = [
    { h: 'Agents still write text.', say: 'An agent writes the definition it changes as text, in any layout, and sends only that definition to <code>strata edit</code>.' },
    { h: 'The text is parsed into a tree.', say: 'Only the tree is kept. The spacing is gone.' },
    { h: 'The tree replaces the old one, if it checks.', say: 'The code around <code>line_total</code> is checked with it before anything is stored.' },
    { h: 'It is printed back as text.', say: 'In one format, the same for every reader. There is no formatter to run.' },
    { h: 'An edit that doesn\'t check is refused.', say: 'This one multiplies a price by a name. The codebase stays as it was.' },
  ];
  B.edit = async (k, { fast, alive }) => {
    const s = STEPS[k], T = $('#edit-term');
    $('#edit-h').textContent = s.h;
    $('#edit-say').innerHTML = '<p></p>'; say($('#edit-say p'), s.say, fast);
    $('#edit-term-title').textContent = '~/shop';
    stage.classList.remove('shake');
    if (k === 4) {
      show('graph');
      graph.set(g0, { focus: 'line_total', fast: true });
      await typeTerm(T, { ...E.refused, input: E.bad }, alive, { fast });
      if (alive()) { $('#edit-graph').classList.remove('shake'); void stage.offsetWidth; graph.shake(); }
      return;
    }
    if (k <= 1) {
      T.innerHTML = cmdLine(E.stored.cmd) + piped(E.sloppy);
      const el = $('#edit-tokens');
      if (k === 0) { show('tokens'); showTokens(el, E.sloppy); el.classList.remove('chips'); return; }
      show('tokens'); showTokens(el, E.sloppy); void el.offsetWidth; el.classList.add('chips');
      await sleep(fast ? 0 : 1400); if (!alive()) return;
      show('tree'); await sleep(50);
      drawTree($('#edit-tree'), parseDefs(E.sloppy), fast);
      return;
    }
    if (k === 2) {
      show('graph');
      graph.set(g0, { focus: 'line_total', changed: new Set(['line_total']), fast });
      return typeTerm(T, { ...E.stored, input: E.sloppy }, alive, { fast });
    }
    show('rendered');
    T.innerHTML = cmdLine(E.stored.cmd) + piped(E.sloppy) + term(E.stored.out);
    T.insertAdjacentHTML('beforeend', cmdLine('strata view line_total --level 2'));
    await typeCode($('#edit-rendered'), E.rendered, alive, { fast, ms: 70 });
  };
}

// ───────────────────────── more of the language ─────────────────────────
{
  const K = 'More of the language';
  feature('adt', {
    kicker: K, title: 'Algebraic data types.',
    steps: [
      { file: 'shapes', code: `type Shape =
  | Circle { radius: f64 }
  | Rect { w: f64, h: f64 }
  | Point

fn area(_s: Shape) -> f64 {
  match _s {
    Circle { radius } => 3.14159 * radius * radius,
    Rect { w, h } => w * h,
    Point => 0.0,
  }
}`, hot: /^type|^\s*\| |match/,
        say: 'A type is a record or a choice of variants. <code>match</code> takes a value apart, and must cover every variant.' },
    ],
  });
  feature('traits', {
    kicker: K, title: 'Traits.',
    steps: [
      { file: 'priced', code: `/// Anything with a price.
trait Priced {
  fn price(self) -> Cents
  /// A default method: every impl gets it.
  fn label(self) -> String {
    f"{self.price()} cents"
  }
}

impl Priced for Tea {
  fn price(self) -> Cents {
    self.grams * 5
  }
}

impl Priced for Cup {
  fn price(self) -> Cents {
    1200
  }
}`, hot: /^trait|^impl/,
        say: 'A trait lists methods, and may give some a default body. A type implements it with an <code>impl</code>. Traits are how code works over several types.' },
    ],
  });
  feature('values', {
    kicker: K, title: 'Values, and visible mutation.',
    steps: [
      { file: 'cart', where: '~/cart', code: `type Cart = { items: List[String] }

fn main(cap console: Console) {
  original := Cart { items: ["tea"] }
  mut cart := original
  add(mut cart, item: "cup")
  console.print(f"{original.items}")
  console.print(f"{cart.items}")
}

/// Changes the caller's cart.
fn add(mut cart: Cart, item: String) {
  mut cart.items.push(item)
}`, hot: /\bmut\b/, outs: [illus('strata run', '["tea"]\n["tea", "cup"]')],
        say: 'Values are never shared: changing <code>cart</code> doesn\'t change <code>original</code>. A variable that changes is <code>mut</code>, and so is every call that may change it.' },
    ],
  });
  feature('comptime', {
    kicker: K, title: 'Code that runs while compiling.',
    steps: [
      { file: 'primes', where: '~/primes', code: `/// The primes below 60, found while compiling.
let small_primes: List[s64] = comptime [n for n in 2..60 where (2..n).all(d -> n % d != 0)]

fn main(cap console: Console) {
  console.print(f"{small_primes}")
}`, hot: /comptime/, outs: [illus('strata run', '[2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59]')],
        say: '<code>comptime e</code> is evaluated by the compiler, and the program keeps only the value.' },
      { title: 'Derived code.', file: 'examples/hello', code: F.derive.options, hot: /^derive/, where: '~/hello', outs: [F.derive.help, F.derive.bad],
        say: '<code>derive CommandLine</code> is Strata code that runs while compiling. It reads the type\'s fields, docs, defaults and constraints, and writes a command-line parser.' },
    ],
  });
  const FOREIGN = `[foreign]
numpy = { python = "numpy" }
regex = { rust = "regex@1" }

use numpy.Numpy
use regex.RegexLibrary

fn spread(cap np: Numpy, xs: List[f64]) -> Result[f64, PythonError] {
  np.std(xs)
}

fn is_sku(cap re: RegexLibrary, text: String) -> Result[Bool, regex.Error] {
  pattern := re.Regex.new("^[A-Z]{3}-[0-9]{4}$")!
  pattern.is_match(text)
}`;
  feature('foreign', {
    kicker: 'Side effects', title: 'Foreign libraries.',
    steps: [
      { file: 'strata.toml · stats.strata', code: FOREIGN, hot: /^\[foreign\]|= \{|^use|cap (np|re)/,
        say: 'A library from C, Rust, Python or TypeScript is a dependency. Strata reads its declarations and writes typed bindings, with the library\'s docs. Each library is a capability, so a signature shows what can call it.' },
    ],
  });
  feature('tasks', {
    kicker: K, title: 'Structured concurrency.',
    steps: [
      { file: 'crawl', code: `(tx, rx) := channel()
scope {
  for url in urls {
    spawn {
      page := race {
        net.fetch(url) as page => page.ok(),
        clock.after(seconds(5)) => None,
      }
      tx.send(page) except return
    }
  }
  tx.close()
  loop {
    select {
      rx.recv() as got => {
        page := got or break
        console.print(f"{page}")
      },
      clock.after(seconds(1)) => console.print("still waiting"),
    }
  }
}`, hot: /^\s*(scope|spawn|select) \{|race \{/,
        say: '<code>spawn</code> starts a task, and a <code>scope</code> ends when all its tasks have. <code>race</code> keeps the first arm to finish and cancels the rest. <code>select</code> waits on several operations and does one. Any function may wait: there is no <code>async</code>.' },
    ],
  });
  feature('memory', {
    kicker: K, title: 'Memory.',
    steps: [
      { file: 'memory', code: `// counted: b shares a's memory
b := a

// an arena: what the body makes is freed at once
for request in requests {
  arena {
    respond(request)
  }
}

// Owned (to try): one owner, no count, every move written
buf: Owned[Bytes] = Owned(files.read_bytes(path)!)
compress(mut buf)
tx.send(move buf)`, hot: /^\s*arena|= Owned\(|move buf/,
        say: 'Memory is reference counted. Values never change, so sharing one is safe and costs a count, and a value held once is updated in place. <code>arena</code> frees a unit of work at once. <code>Owned</code>, still to try, gives a value one owner and no count.' },
    ],
  });
}

// ───────────────────────── one definition's history ─────────────────────────
feature('history', {
  kicker: 'The code is the AST', title: 'One definition\'s history.',
  steps: [
    { file: 'shop', code: D.orders.history.now, hot: /^fn refund/, where: '~/shop', outs: [{ ...D.orders.history.short, illus: true }],
      say: 'Every change is a git commit. <code>strata history refund</code> lists the commits that changed <code>refund</code>, and skips the others.' },
    { title: 'What each commit changed in it.', file: 'shop', code: D.orders.history.now, hot: /Sent/, where: '~/shop', outs: [{ ...D.orders.history.last, illus: true }],
      say: 'Each commit comes with its structural diff: here, a renamed variant. <code>strata revert refund COMMIT</code> puts back that one definition.' },
  ],
});

// ───────────────────────── under the hood ─────────────────────────
{
  // the recorded program in the spec's syntax (the output is the lab's, for its own syntax)
  const STD_SRC = `use std.regex.{parse, show}

fn main(cap console: Console) {
  match parse("(?i)ab|ac") {
    Ok(re) => console.print(show(re)),
    Err(e) => console.print(f"error: {e}"),
  }
}`;
  const facts = [
    ['LLVM', 'One code generator. <code>run</code>, <code>test</code> and <code>verify</code> compile on the JIT, <code>strata build</code> makes executables.'],
    ['std', 'Written in Strata, like the compiler, which builds itself.'],
    ['tasks', 'Green tasks on one carrier thread per core: an idle task takes 17 KB, and a spawn about 7 µs.'],
    ['verify', 'Solvers run in parallel. After a change, only what it reaches is checked, compiled and proven again.'],
    ['∞', 'No limits on loops or recursion: <code>Int</code> grows into a big integer, and running out of stack is a panic that says where.'],
  ];
  $('#facts').innerHTML = facts.map(([b, t], i) => `<div style="transition-delay:${i * 90}ms"><b>${b}</b><span>${t}</span></div>`).join('');
  B.engine = async (k, { fast, alive }) => {
    $$('#facts div').forEach(d => d.classList.add('in'));
    await typeCode($('#std-code'), STD_SRC, alive, { fast: fast || k === 1, ms: 30 });
    if (k === 0) { $('#std-term').innerHTML = '<span class="o-dim">→ run it</span>'; return; }
    await typeTerm($('#std-term'), { ...F.std.run_out, cmd: 'strata run' }, alive, { fast });
    if (alive()) $('#std-term').insertAdjacentHTML('beforeend', '<span class="term-line o-dim">\n// the same tree as Rust\'s regex-syntax: the curated\n// patterns are recorded in tests/data/regex-curated.out</span>');
  };
}

$('#start-cmds').innerHTML = [
  ['curl -fsSL https://strata-lang.dev/install.sh | sh', ''],
  ['strata --file examples/math.strata verify', 'prove what can be proven, fuzz the rest'],
  ['strata run examples/wc -- README.md', 'a program, compiled on the JIT'],
  ['strata init && strata add examples/orders.strata', 'a package: every change checked and logged'],
  ['strata holes', 'what is left to implement'],
].map(([c, n]) => cmdLine(c).replace('</span></span>', `</span>${n ? `  <span class="c">// ${esc(n)}</span>` : ''}</span>`)).join('');

// ───────────────────────── start: from the address, if it names a slide ─────────────────────────
{
  const [id, k] = location.hash.slice(1).split('/');
  const i = slides.findIndex(s => s.id === id);
  // (`?still`: each slide at once, as when stepping back: for screenshots)
  go(i < 0 ? 0 : i, k ? +k - 1 : 0, /still/.test(location.search) ? -1 : 1);
}
