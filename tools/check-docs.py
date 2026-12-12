# usage: tools/check-docs.py STRATA ROOT FILE...: `strata check` on each Strata block of each page
# (```strata in markdown, <pre class="strata"> in HTML; `nocheck` after the fence skips one).
# A block's top-level definitions join the page's context (replacing same names);
# its other top-level lines are checked as the body of a function.
import sys, re, html, subprocess, tempfile
S, root, files = sys.argv[1], sys.argv[2], sys.argv[3:]
DEF = re.compile(r'^(///|use |fn |type |distinct |contract |impl |test |law |let |extern |pub |noalloc |@)')
def blocks(f):
    t = open(f).read()
    pat = r'<pre class="strata"[^>]*>(.*?)</pre>' if f.endswith('.html') else r'```strata([^\n]*)\n(.*?)```'
    for m in re.finditer(pat, t, re.S):
        if f.endswith('.html'):
            if 'nocheck' in m.group(0)[:40]: continue
            yield t[:m.start()].count('\n')+1, html.unescape(re.sub(r'<[^>]+>', '', m.group(1)))
        else:
            if 'nocheck' in m.group(1): continue
            yield t[:m.start()].count('\n')+1, m.group(2)
def split(src):
    defs, stmts, cur = [], [], None
    for l in src.splitlines():
        if l and not l[0].isspace() and l[0] not in '})]':
            cur = 'd' if DEF.match(l) else 's'
        (defs if cur == 'd' else stmts).append(l)
    return '\n'.join(defs), '\n'.join(stmts)
def name(d):
    m = re.match(r'(?:///.*\n)*(?:pub )?(?:distinct )?(?:noalloc )?(fn|type|contract|law|test|let)\s+"?([\w ]+)', d)
    return m and m.group(2)
def chunks(defs):
    out, cur = [], []
    for l in defs.splitlines():
        if l and not l[0].isspace() and l[0] not in '})]' and not (cur and cur[-1].startswith('///')) and not (cur and cur[-1].startswith('@')):
            if cur: out.append('\n'.join(cur))
            cur = []
        cur.append(l)
    if cur: out.append('\n'.join(cur))
    return [c for c in out if c.strip()]
def check(src):
    d = tempfile.mkdtemp()
    open(d+'/strata.toml','w').write('[package]\nname = "example"\n')
    open(d+'/main.strata','w').write(src)
    r = subprocess.run([S,'check',d,'--core',root+'/core','--std',root+'/std'],capture_output=True,text=True,timeout=120)
    subprocess.run(['rm','-rf',d])
    return r.returncode == 0 and 'ok:' in r.stdout, (r.stdout+r.stderr).replace(d+'/','').strip()
bad = n = 0
for f in files:
    ctx = {}
    for line, src in blocks(f):
        n += 1
        defs, stmts = split(src)
        own = chunks(defs)
        mod = lambda c: c.split('.{')[0] if '{' in c else c.rsplit('.',1)[0]
        mine = {(mod(c) if c.startswith('use ') else name(c) or c): c for c in own}
        uses = [c for c in own if c.startswith('use ')]
        others = [c for k, c in ctx.items() if k not in mine and not c.startswith('use ')]
        mods = {c.split('.{')[0] if '{' in c else c.rsplit('.',1)[0] for c in uses}
        ctxuses = [c for c in ctx.values() if c.startswith('use ') and c not in uses and (c.split('.{')[0] if '{' in c else c.rsplit('.',1)[0]) not in mods]
        body = '\n'.join(ctxuses + uses + others + [c for c in own if not c.startswith('use ')])
        if stmts.strip():
            body += '\n\nfn example_block() {\n  _ := () -> {\n' + stmts + '\n  }\n}\n'
        ok, out = check(body + '\n')
        if ok: ctx.update(mine)
        else:
            bad += 1; print(f'{f}:{line}: FAIL\n  ' + '\n  '.join(out.splitlines()[:4]))
print(f"{n} blocks, {bad} failing")
sys.exit(1 if bad else 0)
