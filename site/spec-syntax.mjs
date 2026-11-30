// Rewrites code recorded from the current compiler (the lab) into the syntax SPEC.md
// specifies, for the slides whose examples the lab runs but the spec writes differently.
// What comes out is illustrative: the tour tags those panes so.
//
// The rewrites, each applied to definitions, diffs and outputs alike:
//   - `from m use a, b` becomes `use m.{a, b}`;
//   - a trait's or impl's `model` becomes `ghost`, and a top-level `lemma` a `law`;
//   - a test named by a string becomes an identifier, the string its `///` doc;
//   - an argument is named unless its parameter starts with `_`, or it is a variable
//     of the parameter's name (a pun), for every function and method the examples define;
//   - names that are keywords in the spec are renamed (`RENAMES`), and so is the
//     method `with`, which becomes std's `inserted`.

/** Every keyword of SPEC.md §1.3. */
export const KEYWORDS = new Set(('fn type distinct trait impl test law lemma extern pub use as mock derive with blocking pure ghost ' +
  'let mut cap comptime move if else match while for in loop return break continue assert dbg except or ' +
  'true false is self Self it old spawn scope await select race supervised arena frozen ' +
  'requires ensures holds invariant decreases where assumed by assume calc simplify once unfold witness arithmetic nonlinear bits compute auto').split(' '));

/** Names in the examples that are keywords in the spec, and what they become. */
export const RENAMES = { holds: 'holds_lease' };

/** A test's name as an identifier: `refund keeps the fee` → `refund_keeps_the_fee`. */
export const testIdent = s => s.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '') || 'unnamed';
const sentence = s => { const t = s.trim(); return (t[0] || '').toUpperCase() + t.slice(1) + (/[.!?]$/.test(t) ? '' : '.'); };

/** Split `s` at its top-level commas (outside brackets, braces and strings). */
function splitTop(s) {
  const out = []; let depth = 0, cur = '', str = false;
  for (let i = 0; i < s.length; i++) {
    const c = s[i];
    if (str) { cur += c; if (c === '\\') { cur += s[++i] ?? ''; } else if (c === '"') str = false; continue; }
    if (c === '"') { str = true; cur += c; continue; }
    if ('([{'.includes(c)) depth++;
    else if (')]}'.includes(c)) depth--;
    if (c === ',' && depth === 0) { out.push(cur); cur = ''; continue; }
    cur += c;
  }
  if (cur.trim()) out.push(cur);
  return out;
}
/** The text from `open` (an opening bracket at s[i]) to its match: [inner, end index]. */
function balanced(s, i) {
  const open = s[i], close = { '(': ')', '[': ']', '{': '}' }[open];
  let depth = 0, str = false;
  for (let j = i; j < s.length; j++) {
    const c = s[j];
    if (str) { if (c === '\\') j++; else if (c === '"') str = false; continue; }
    if (c === '"') { str = true; continue; }
    if (c === '(' || c === '[' || c === '{') depth++;
    else if (c === ')' || c === ']' || c === '}') { depth--; if (depth === 0) return c === close ? [s.slice(i + 1, j), j] : null; }
  }
  return null;
}

/** The parameter lists of the functions and methods defined in `texts`: name → [{ method, params }]. */
export function signatures(texts) {
  const table = new Map();
  for (const t of texts) {
    for (const m of t.matchAll(/\b(fn|law|lemma)\s+(\w+)\s*(\[[^\]]*\])?\s*\(/g)) {
      const b = balanced(t, m.index + m[0].length - 1); if (!b) continue;
      const params = []; let pending = [];
      for (const p of splitTop(b[0])) {
        const q = p.trim().replace(/^(\/\/\/[^\n]*\n\s*)*/, '').replace(/^(mut|cap|comptime)\s+/, '');
        if (!q) continue;
        const name = q.match(/^\w+/)?.[0]; if (!name) continue;
        if (q.includes(':')) { params.push(...pending, name); pending = []; } else pending.push(name);
      }
      params.push(...pending);
      const method = params[0] === 'self';
      const sig = { method, params: method ? params.slice(1) : params };
      const list = table.get(m[2]) || [];
      if (!list.some(x => x.method === sig.method && x.params.join() === sig.params.join())) list.push(sig);
      table.set(m[2], list);
    }
  }
  return table;
}

/** Name each positional argument of the calls `s` makes to the functions in `table`. */
function nameArguments(s, table) {
  let out = '', i = 0;
  const re = /(\.)?\b(\w+)(\[[^\]\n]*\])?\(/g;
  let m;
  while ((m = re.exec(s))) {
    const [all, dot, name] = m;
    const sigs = table.get(name);
    const before = s.slice(Math.max(0, m.index - 8), m.index);
    if (!sigs || /\b(fn|law|lemma)\s+$/.test(before)) continue;
    const open = m.index + all.length - 1;
    const b = balanced(s, open); if (!b) continue;
    const args = splitTop(b[0]);
    const sig = sigs.find(x => x.method === !!dot && x.params.length === args.length) || (!dot && sigs.find(x => !x.method && x.params.length === args.length));
    if (!sig) continue;
    const named = args.map((a, k) => {
      const p = sig.params[k], lead = a.match(/^\s*/)[0], v = a.trim();
      if (p.startsWith('_') || /^\w+\s*:(?!:)/.test(v) && !/^\w+\s*:\s*$/.test(v)) return lead + nameArguments(v, table);
      const bare = v.replace(/^(mut|cap|move)\s+/, '');
      if (bare === p) return lead + v;
      return `${lead}${p}: ${nameArguments(v, table)}`;
    });
    out += s.slice(i, open + 1) + named.join(',') + ')';
    i = b[1] + 1; re.lastIndex = i;
  }
  return out + s.slice(i);
}

/** A rewriter for code (definitions, diffs' sides, outputs) given the examples' signatures. */
export function specRewriter(table) {
  return function toSpec(s) {
    if (typeof s !== 'string' || !s) return s;
    if (s === 'lemma') return 'law'; // a definition's kind, in `strata diff --json`
    // imports
    s = s.replace(/\bfrom ([\w.]+) use ((?:[^\n]*,[ \t]*\n)*[^\n]*)/g, (_, m, list) => `use ${m}.{${list.replace(/\s*$/, '')}}`);
    // a record built from another: `{ ...base, f: v }`
    s = s.replace(/\{ \.\.(?=[a-z_])/g, '{ ...');
    // ghost state, laws
    s = s.replace(/^(\s*)model(\s+\w+\s*[:=])/gm, '$1ghost$2').replace(/^(\s*(?:pub\s+)?)lemma(\s+\w)/gm, '$1law$2');
    // a law's statement follows `holds`: `law l(…) {` becomes `law l(…) holds {`
    s = s.replace(/^([ \t]*law \w+(?:\[[^\]\n]*\])?\([^\n]*\)) \{$/gm, '$1 holds {');
    // tests named by strings: a doc line above a definition, an identifier everywhere
    s = s.replace(/^([ \t]*)test "((?:[^"\\]|\\.)*)" \{/gm, (all, ind, name, off, str) => {
      const prev = str.slice(0, off).split('\n').at(-2) ?? '';
      return (/^\s*\/\/\//.test(prev) ? '' : `${ind}/// ${sentence(name)}\n`) + `${ind}test ${testIdent(name)} {`;
    });
    s = s.replace(/\btest "((?:[^"\\]|\\.)*)"/g, (_, name) => `test ${testIdent(name)}`);
    // names that are keywords: `.with(` is std's `inserted`; `holds` as a function's name
    s = s.replace(/\.with\(/g, '.inserted(');
    s = s.replace(/(\bfn\s+|(?<![\w.])(?=holds\()|(?<=[{,]\s*)(?=holds\s*[,}]))holds\b/g, (w, pre) => (pre || '') + RENAMES.holds);
    return nameArguments(s, table);
  };
}

/** `toSpec` applied to every string of a value, objects and lists included. */
export function deep(v, f, diff = null) {
  if (typeof v === 'string') return f(v);
  if (Array.isArray(v)) return v.map(x => deep(x, f, diff));
  if (v && typeof v === 'object') {
    if (v.lineDiff && diff) return diff(v);
    return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, deep(x, f, diff)]));
  }
  return v;
}
