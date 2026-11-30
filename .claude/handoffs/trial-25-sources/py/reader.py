import inspect, json, re, sys, importlib
m = importlib.import_module(sys.argv[1])
names = getattr(m, "__all__", None) or [n for n in dir(m) if not n.startswith("_")]
def para(doc):
    out = []
    for l in (doc or "").strip().splitlines():
        if not l.strip():
            if out: break
            continue
        out.append(l.strip())
    return out
def required(f):
    try:
        s = inspect.signature(f)
    except (TypeError, ValueError):
        n = getattr(f, "nin", None)
        return ["x%d" % i for i in range(1, n + 1)] if isinstance(n, int) else None
    out = []
    for p in s.parameters.values():
        if p.name == "self": continue
        if p.kind in (p.VAR_POSITIONAL, p.VAR_KEYWORD): continue
        if p.default is p.empty and p.kind != p.KEYWORD_ONLY: out.append(p.name)
    return out
def attributes(doc):
    lines = (doc or "").splitlines(); out = []; on = False
    for i, l in enumerate(lines):
        if l.strip() == "Attributes" and i + 1 < len(lines) and set(lines[i + 1].strip()) == {"-"}:
            on = True; continue
        if on:
            if l.strip() and set(l.strip()) == {"-"}: continue
            if l.strip() and i + 1 < len(lines) and lines[i + 1].strip() and set(lines[i + 1].strip()) == {"-"}: break
            g = re.match(r"^\s{0,4}(\w+)\s*:", l)
            if g: out.append(g.group(1))
    return out
items = []
for n in names:
    try: o = getattr(m, n)
    except Exception: continue
    if inspect.isclass(o):
        ms = []
        for k, f in inspect.getmembers(o):
            if k.startswith("_") or not callable(f) or inspect.isclass(f): continue
            r = required(f)
            if r is not None: ms.append({"name": k, "params": r, "doc": para(f.__doc__)})
        items.append({"kind": "class", "name": n, "params": required(o) or [], "doc": para(o.__doc__), "methods": ms, "attributes": attributes(o.__doc__)})
    elif callable(o):
        r = required(o)
        if r is not None: items.append({"kind": "function", "name": n, "params": r, "doc": para(o.__doc__)})
print(json.dumps({"module": sys.argv[1], "version": str(getattr(importlib.import_module(sys.argv[1].split(".")[0]), "__version__", "")), "items": items}))
