"""Trial 9: measure SPEC.md §1's lexical rules (STRATA_SYNTAX_2) on the repository.

For each stored module: view it in the lab's syntax and in the second, parse each
back with its own syntax, and compare the two trees (`strata parse`). Count the
names each rule breaks and the literals whose text changes. For tests/cases, read
each source text (`text = ...` and `*.st`) with both syntaxes.

usage: python3 tools/lab/syntax_2_measure.py STRATA OUT_DIR
"""
import concurrent.futures, json, os, re, subprocess, sys, tomllib, collections

STRATA, OUT = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.makedirs(OUT, exist_ok=True)

def run(args, second, stdin=None, names_allowed=False):
    env = dict(os.environ, STRATA_HOME=ROOT, STRATA_PAGER="cat")
    env.pop("STRATA_SYNTAX_2", None)
    env.pop("STRATA_SYNTAX_2_NAMES", None)
    if second:
        env["STRATA_SYNTAX_2"] = "1"
    if names_allowed:
        env["STRATA_SYNTAX_2_NAMES"] = "allow"
    r = subprocess.run(["perl", "-e", "alarm 300; exec @ARGV", STRATA, "--no-pager"] + args,
                       input=stdin, capture_output=True, text=True, env=env, cwd=ROOT)
    # `strata parse` writes its error to standard output
    return r.returncode, r.stdout, r.stderr + (r.stdout if r.returncode else "")

def modules():
    out = []
    for pkg in ["compiler", "std", "core"]:
        for d, _, fs in os.walk(os.path.join(ROOT, pkg)):
            if "/c/" in d + "/" or "/.strata" in d:
                continue
            for f in fs:
                if f.endswith(".strata"):
                    rel = os.path.relpath(os.path.join(d, f), os.path.join(ROOT, pkg))[:-7]
                    out.append((pkg, pkg, rel.replace("/", ".")))
    ex = os.path.join(ROOT, "examples")
    for e in sorted(os.listdir(ex)):
        p = os.path.join(ex, e)
        if e.endswith(".strata"):
            out.append(("examples", "examples/" + e, "main"))
        elif os.path.isdir(p) and os.path.exists(os.path.join(p, "strata.toml")):
            for d, _, fs in os.walk(p):
                if "/.strata" in d:
                    continue
                for f in fs:
                    if f.endswith(".strata"):
                        rel = os.path.relpath(os.path.join(d, f), p)[:-7]
                        out.append(("examples", "examples/" + e, rel.replace("/", ".")))
    return out

NEW_KEYWORDS = set("""fn type distinct trait impl test law lemma extern pub use from as mock derive with
blocking pure model mut cap comptime if else match while for in loop return break continue assert debug
except or true false is self Self it old spawn scope await select race supervised arena frozen requires
ensures holds invariant decreases where assumed by assume calc simplify once unfold witness arithmetic
nonlinear bits compute auto""".split())

KNOWN_ESCAPES = set('nt r0"\\xu'.replace(" ", ""))

def literals(text):
    """Each string literal of lab-syntax text: (kind, body). kind: plain or fstring."""
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c == "/" and text.startswith("//", i):
            j = text.find("\n", i)
            i = n if j < 0 else j
            continue
        if c == '"' or (c == "f" and i + 1 < n and text[i + 1] == '"' and not (i and (text[i-1].isalnum() or text[i-1] == "_"))):
            kind = "fstring" if c == "f" else "plain"
            j = i + (2 if c == "f" else 1)
            depth = 0
            while j < n:
                if text[j] == "\\":
                    j += 2
                    continue
                if kind == "fstring" and text[j] == "{" and not text.startswith("{{", j):
                    depth += 1
                elif kind == "fstring" and text[j] == "}" and depth > 0:
                    depth -= 1
                elif text[j] == '"' and depth == 0:
                    break
                elif kind == "fstring" and text.startswith("{{", j) and depth == 0:
                    j += 2
                    continue
                elif kind == "fstring" and text.startswith("}}", j) and depth == 0:
                    j += 2
                    continue
                j += 1
            out.append((kind, text[i + (2 if c == "f" else 1):j]))
            i = j + 1
            continue
        i += 1
    return out

def literal_changes(text):
    """What of each literal reads differently in the second syntax."""
    counts = collections.Counter()
    samples = collections.defaultdict(list)
    for kind, body in literals(text):
        counts["literals"] += 1
        unknown = [m.group(0) for m in re.finditer(r"\\(.)", body) if m.group(1) not in KNOWN_ESCAPES]
        if re.search(r"\\x[0-7][0-9a-fA-F]", body):
            counts["`\\x..` escape (gone)"] += 1
        if unknown:
            counts["unknown escape kept as written (`\\d`, `\\{`): becomes `\\\\` or r\"…\""] += 1
            samples["unknown escape"].append(body[:60])
        if kind == "fstring":
            counts["f-strings"] += 1
            if "{{" in body or "}}" in body:
                counts["f-string with `{{` `}}`: becomes `\\{` `\\}`"] += 1
            if fstring_has_spec(body):
                counts["f-string with a format spec (none in the second syntax)"] += 1
                samples["format spec"].append(body[:60])
    return counts, samples

def fstring_has_spec(body):
    i, n = 0, len(body)
    while i < n:
        if body.startswith("{{", i) or body.startswith("}}", i):
            i += 2; continue
        if body[i] == "\\":
            i += 2; continue
        if body[i] == "{":
            depth, j, instr = 0, i + 1, False
            while j < n:
                ch = body[j]
                if instr:
                    if ch == "\\": j += 1
                    elif ch == '"': instr = False
                elif ch == '"': instr = True
                elif ch in "([{": depth += 1
                elif ch in ")]}":
                    if depth == 0: break
                    depth -= 1
                elif ch == ":" and depth == 0 and not body.startswith("::", j):
                    return True
                j += 1
            i = j + 1; continue
        i += 1
    return False

def reserved_names(err):
    """The keywords the second syntax's parser found used as names."""
    m = re.search(r"keywords used as names \(every keyword is reserved\): (.*)", err)
    return [x.split(" ")[1] for x in m.group(1).split(", ")] if m else []

def measure_module(item):
    group, target, module = item
    tag = (target + "." + module).replace("/", "_")
    _, old, e1 = run(["--file", target, "view", module, "--proofs"], False)
    _, new, e2 = run(["--file", target, "view", module, "--proofs"], True)
    if not old.strip():
        return dict(group=group, target=target, module=module, error="view failed: " + e1[:200])
    po, pn = os.path.join(OUT, tag + ".old.st"), os.path.join(OUT, tag + ".new.st")
    open(po, "w").write(old); open(pn, "w").write(new)
    c1, tree_old, _ = run(["parse", po], False)
    c2, tree_new, err_new = run(["parse", pn], True)
    reserved = reserved_names(err_new)
    if reserved:
        c2, tree_new, err_new = run(["parse", pn], True, names_allowed=True)
    _, toks, _ = run(["lex", po], False)
    non_ascii = sorted({m.group(1) for m in re.finditer(r"Ident\((.*)\)$", toks, re.M) if not m.group(1).isascii()})
    counts, samples = literal_changes(old)
    return dict(group=group, target=target, module=module, lines=old.count("\n"),
                old_parses=c1 == 0, round_trip=c1 == 0 and c2 == 0 and tree_old == tree_new,
                new_error=(err_new.strip() or tree_new[:300]) if c2 else ("" if tree_old == tree_new else "trees differ"),
                non_ascii=non_ascii, literal_counts=dict(counts), samples={k: v[:5] for k, v in samples.items()},
                text_changed=old != new, reserved=reserved)

def case_texts():
    base = os.path.join(ROOT, "tests", "cases")
    for f in sorted(os.listdir(base)):
        p = os.path.join(base, f)
        if f.endswith(".toml"):
            try:
                doc = tomllib.load(open(p, "rb"))
            except Exception:
                continue
            for k, step in enumerate(doc.get("step", [])):
                if "text" in step and str(step.get("save", "")).endswith((".strata", ".st")):
                    yield (f[:-5] + "#" + str(k), step["text"])
        elif os.path.isdir(p):
            for d, _, fs in os.walk(p):
                for g in fs:
                    if g.endswith(".st"):
                        yield (os.path.relpath(os.path.join(d, g), base), open(os.path.join(d, g), encoding="utf-8", errors="replace").read())

def measure_text(item):
    name, text = item
    tag = re.sub(r"[^A-Za-z0-9_.-]", "_", name)
    path = os.path.join(OUT, "case-" + tag + ".st")
    open(path, "w").write(text)
    c1, t1, e1 = run(["parse", path], False)
    c2, t2, e2 = run(["parse", path], True)
    reserved = reserved_names(e2)
    if reserved:
        c2, t2, e2 = run(["parse", path], True, names_allowed=True)
    counts, samples = literal_changes(text)
    return dict(name=name, old_parses=c1 == 0, new_parses=c2 == 0, same_tree=c1 == 0 and c2 == 0 and t1 == t2,
                new_error=e2.strip()[:400] if c2 else ("" if t1 == t2 else "trees differ"),
                literal_counts=dict(counts), reserved=reserved)

if __name__ == "__main__":
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get("JOBS", "6"))) as pool:
        mods = list(pool.map(measure_module, modules()))
        json.dump(mods, open(os.path.join(OUT, "modules.json"), "w"), indent=1)
        cases = list(pool.map(measure_text, list(case_texts())))
        json.dump(cases, open(os.path.join(OUT, "cases.json"), "w"), indent=1)
    print(len(mods), "modules,", len(cases), "case texts")
