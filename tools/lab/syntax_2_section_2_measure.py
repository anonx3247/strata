"""Trial 19: measure SPEC.md §2's syntax (STRATA_SYNTAX_2) on the repository.

For each stored module: view it with trial 9's printer (BASE, the flag set) and
with this one's (STRATA, the flag set), and in the lab's syntax. Read this
printer's text back with the flag, its stored forms lowered to the lab's
(STRATA_SYNTAX_2_FORMS=lowered), and compare with the lab's text read by the
lab's parser: the round trip. Read it again with the second syntax's stored
forms to count the nodes stored differently. Classify the lines that differ
from trial 9's text by rule. For tests/cases, read each source text with both
syntaxes.

usage: python3 tools/lab/syntax_2_section_2_measure.py STRATA BASE OUT_DIR [MODULE_FILTER]
"""
import collections, concurrent.futures, difflib, json, os, re, subprocess, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
_argv = sys.argv
sys.argv = [_argv[0], _argv[1], _argv[3]]
import syntax_2_measure as nine
sys.argv = _argv

STRATA, BASE, OUT = (os.path.abspath(a) for a in sys.argv[1:4])
FILTER = sys.argv[4] if len(sys.argv) > 4 else ""
ROOT = nine.ROOT
os.makedirs(OUT, exist_ok=True)

def run(binary, args, second, forms=None, indent=None, names_allowed=True):
    env = dict(os.environ, STRATA_HOME=ROOT, STRATA_PAGER="cat")
    for k in ["STRATA_SYNTAX_2", "STRATA_SYNTAX_2_NAMES", "STRATA_SYNTAX_2_FORMS", "STRATA_INDENT"]:
        env.pop(k, None)
    if second:
        env["STRATA_SYNTAX_2"] = "1"
        if names_allowed:
            env["STRATA_SYNTAX_2_NAMES"] = "allow"
    if forms:
        env["STRATA_SYNTAX_2_FORMS"] = forms
    if indent:
        env["STRATA_INDENT"] = indent
    r = subprocess.run(["perl", "-e", "alarm 300; exec @ARGV", binary, "--no-pager"] + args,
                       input=None, capture_output=True, text=True, env=env, cwd=ROOT)
    return r.returncode, r.stdout, r.stderr + (r.stdout if r.returncode else "")

STORED_FORMS = {
    "Index.at": r'Var\("Index\.at"\)', "Index.set": r'Var\("Index\.set"\)',
    "range_inclusive": r'Var\("\$core:range_inclusive"\)', "range_from": r'Var\("\$core:range_from"\)',
    "bit traits": r'Var\("(BitAnd\.and|BitOr\.or|BitXor\.xor|Shl\.shl|Shr\.shr)"\)',
    "concat of Display.text": r'Var\("\$core:concat"\)', "flat_map": r'Var\("\$core:flat_map"\)',
    "chain middles bound": r'Bind\("\$middle_', "debug": r'Var\("\$core:debug"\)',
}

CHAIN = re.compile(r"(<=?|>=?) [^&|]*? (<=?|>=?) ")

def rule_of(base_line, new_line):
    if "|>" in new_line:
        return "pipes"
    if re.search(r"\?\?|!!| or | except ", base_line + " " + new_line):
        return "or/except"
    if CHAIN.search(new_line) and not CHAIN.search(base_line):
        return "chained comparisons"
    return "other"

def line_changes(base, new):
    counts = collections.Counter()
    samples = collections.defaultdict(list)
    a, b = base.split("\n"), new.split("\n")
    for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
        if tag == "equal":
            continue
        olds, news = a[i1:i2], b[j1:j2]
        for k, nl in enumerate(news):
            ol = olds[k] if k < len(olds) else ""
            r = rule_of(" ".join(olds), nl)
            counts[r] += 1
            if len(samples[r]) < 4:
                samples[r].append((" / ".join(x.strip() for x in olds)[:160], nl.strip()[:160]))
        if len(olds) > len(news):
            counts["lines removed"] += len(olds) - len(news)
    return counts, samples

def measure_module(item):
    group, target, module = item
    tag = (target + "." + module).replace("/", "_")
    _, lab, e0 = run(STRATA, ["--file", target, "view", module, "--proofs"], False)
    _, base, _ = run(BASE, ["--file", target, "view", module, "--proofs"], True)
    _, new, e2 = run(STRATA, ["--file", target, "view", module, "--proofs"], True)
    if not lab.strip() or not new.strip():
        return dict(group=group, target=target, module=module, error="view failed: " + (e0 + e2)[:300])
    paths = {k: os.path.join(OUT, tag + "." + k + ".st") for k in ["lab", "base", "new"]}
    for k, v in [("lab", lab), ("base", base), ("new", new)]:
        open(paths[k], "w").write(v)
    c1, tree_lab, _ = run(STRATA, ["parse", paths["lab"]], False)
    c2, tree_low, err = run(STRATA, ["parse", paths["new"]], True, forms="lowered")
    c3, tree_spec, _ = run(STRATA, ["parse", paths["new"]], True)
    forms = {k: len(re.findall(p, tree_spec)) for k, p in STORED_FORMS.items()}
    spec_lines = tree_spec.split("\n")
    low_lines = tree_low.split("\n")
    changed_defs = sum(1 for x, y in zip(spec_lines, low_lines) if x != y)
    counts, samples = line_changes(base, new)
    return dict(group=group, target=target, module=module, lines=new.count("\n"),
                round_trip=c1 == 0 and c2 == 0 and tree_lab == tree_low,
                error="" if c2 == 0 else err.strip()[:400],
                trees_differ=c1 == 0 and c2 == 0 and tree_lab != tree_low,
                definitions=len(low_lines) - 1, definitions_stored_differently=changed_defs,
                stored_forms=forms, line_changes=dict(counts),
                samples={k: v for k, v in samples.items()},
                changed_lines_vs_trial_9=sum(v for k, v in counts.items() if k != "lines removed"))

def measure_text(item):
    name, text = item
    tag = re.sub(r"[^A-Za-z0-9_.-]", "_", name)
    path = os.path.join(OUT, "case-" + tag + ".st")
    open(path, "w").write(text)
    c1, t1, _ = run(STRATA, ["parse", path], False)
    c2, t2, e2 = run(STRATA, ["parse", path], True, forms="lowered")
    c9, t9, _ = run(BASE, ["parse", path], True)
    return dict(name=name, old_parses=c1 == 0, base_parses=c9 == 0, new_parses=c2 == 0,
                same_tree=c1 == 0 and c2 == 0 and t1 == t2,
                new_error=e2.strip()[:300] if c2 else ("" if t1 == t2 else "trees differ"))

if __name__ == "__main__":
    mods = [m for m in nine.modules() if FILTER in m[1] + "." + m[2]]
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        out = list(pool.map(measure_module, mods))
        json.dump(out, open(os.path.join(OUT, "modules.json"), "w"), indent=1)
        if not FILTER:
            cases = list(pool.map(measure_text, list(nine.case_texts())))
            json.dump(cases, open(os.path.join(OUT, "cases.json"), "w"), indent=1)
    print(len(out), "modules")
