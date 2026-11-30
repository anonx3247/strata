#!/usr/bin/env python3
"""Ports the lab-language modules of next/compiler to Strata-next text.

Throwaway: it reads each module as `strata view MODULE --proofs` text (run in
next/compiler) and writes next/compiler-next/MODULE.st. The rewriting is by
tokens; what it cannot settle is in the fix-up tables below or in GAPS.md.

    python3 next/tools/port.py [--report] [MODULE…]
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LAB = os.path.join(ROOT, "compiler")
OUT = os.path.join(ROOT, "compiler-next")

# The modules of Phase A, in dependency order.
MODULES = [
    "tree", "token", "written", "program", "lex",
    "parse_cursor", "sugar", "parse_types", "parse_patterns",
    "parse_expressions", "parse_statements", "parse",
    "walk", "number", "world", "read", "builtin_keys", "types", "patterns",
    "state", "infer", "declare", "settle", "elaborate", "laws", "dump",
]

# Lab modules left out: their tests read files through std.fs.Disk.
LEFT_OUT = ["parse_tests", "elaborate_tests", "lab_backend_samples"]

# The tree's field names put back to the spec's (SPEC.md section 3). Only a
# name in a field's place is renamed: after `.`, as a label, or as a pun.
FIELDS = {
    "typed": "_type", "declared": "_type", "implemented": "_trait",
    "is_pure": "_pure", "blocking": "_blocking", "required": "_requires",
    "held": "_holds", "supervised": "_supervised",
    "decreasing": "_decreases", "assumed": "_assumed", "once": "_once",
    "proven": "_law", "used": "_law",
}
ATOMS = {"AtComptime": "Comptime"}

# Keywords of the new language (SPEC.md 1.3).
NEW_KEYWORDS = set("""
fn type distinct trait impl test law lemma extern pub use as mock derive with
blocking pure ghost let mut cap comptime move if else match while for in loop
return break continue assert dbg except or true false is self Self it old
spawn scope await select race supervised arena frozen requires ensures holds
invariant decreases where assumed by assume calc simplify once unfold witness
arithmetic nonlinear bits compute auto
""".split())

# Words the lab's own syntax uses in the views; any other new keyword in a
# view is a name, and gets a suffix.
LAB_SYNTAX = set("""
fn type pub use as mut if else match while for in return break continue
assert except or true false is it old requires ensures invariant decreases
where lemma test let from distinct loop
""".split())

# New keywords the lab code uses as names, and the names they get; any other
# gets the suffix `_`.
KEYWORD_NAMES = {"bits": "width"}

# Words of the lab's syntax that the lab also takes as names.
CONTEXTUAL = set("invariant decreases requires ensures lemma test distinct old where".split())

# Lab builtins whose core function has another name.
BUILTINS = {"print": "print_line"}
INTERIM = {"print_line"}

PUNCTUATION = sorted("""
<=> ==> ... ..= .. |> ** << >> := -> => == != <= >= && || += -= *= /= %=
( ) [ ] { } , : . = < > + - * / % ! ? | & ^ ;
""".split(), key=len, reverse=True)

OPEN = {"(": ")", "[": "]", "{": "}"}
CLOSE = {")", "]", "}"}
ASSIGN = {"=", "+=", "-=", "*=", "/=", "%="}


class Token:
    __slots__ = ("kind", "text", "space", "parts")

    def __init__(self, kind, text, space, parts=None):
        self.kind = kind      # name, number, string, format, comment, mark, hole
        self.text = text
        self.space = space    # the white space before it
        self.parts = parts    # a format string's parts: text, or tokens

    def __repr__(self):
        return f"<{self.kind} {self.text!r}>"


def tokenize(text):
    tokens = []
    i, n = 0, len(text)
    while i < n:
        start = i
        while i < n and text[i] in " \t\n":
            i += 1
        space = text[start:i]
        if i >= n:
            if tokens:
                tokens.append(Token("end", "", space))
            break
        c = text[i]
        if text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            tokens.append(Token("comment", text[i:j], space))
            i = j
        elif c == '"' or (c in "rf" and text.startswith('"', i + 1)):
            if c == "r":
                j = text.index('"', i + 2) + 1
                tokens.append(Token("string", text[i:j], space))
            elif c == "f":
                parts, j = format_parts(text, i + 2)
                tokens.append(Token("format", None, space, parts))
            else:
                j = i + 1
                while text[j] != '"':
                    j += 2 if text[j] == "\\" else 1
                j += 1
                tokens.append(Token("string", escapes(text[i:j]), space))
            i = j
        elif c.isalpha() or c == "_":
            j = i
            while j < n and (text[j].isalnum() or text[j] == "_"):
                j += 1
            tokens.append(Token("name", text[i:j], space))
            i = j
        elif c.isdigit():
            j = i
            while j < n and (text[j].isalnum() or text[j] == "_"):
                j += 1
            if text.startswith(".", j) and j + 1 < n and text[j + 1].isdigit() \
                    and not (tokens and tokens[-1].text == "."):
                j += 1
                while j < n and (text[j].isalnum() or text[j] == "_"):
                    j += 1
            tokens.append(Token("number", text[i:j], space))
            i = j
        elif c == "?" and i + 1 < n and (text[i + 1].isalpha() or text[i + 1] == "_") \
                and (space or not tokens or tokens[-1].kind == "mark" and tokens[-1].text not in CLOSE):
            j = i + 1
            while j < n and (text[j].isalnum() or text[j] == "_"):
                j += 1
            tokens.append(Token("hole", text[i:j], space))
            i = j
        else:
            for mark in PUNCTUATION:
                if text.startswith(mark, i):
                    tokens.append(Token("mark", mark, space))
                    i += len(mark)
                    break
            else:
                raise SystemExit(f"port: cannot read {text[i:i + 20]!r}")
    return tokens


def format_parts(text, i):
    """The parts of a format string whose text starts at i; and its end."""
    parts = []
    piece = ""
    while text[i] != '"':
        if text[i] == "\\":
            piece += escapes(text[i:i + 2])
            i += 2
        elif text.startswith("{{", i) or text.startswith("}}", i):
            piece += "\\" + text[i]
            i += 2
        elif text[i] == "{":
            depth, j = 1, i + 1
            while depth:
                if text[j] == '"':
                    j += 1
                    while text[j] != '"':
                        j += 2 if text[j] == "\\" else 1
                elif text[j] == "{":
                    depth += 1
                elif text[j] == "}":
                    depth -= 1
                j += 1
            parts.append(piece)
            piece = ""
            parts.append(on_one_line(tokenize(text[i + 1:j - 1])))
            i = j
        else:
            piece += text[i]
            i += 1
    parts.append(piece)
    return parts, i + 1


def escapes(text):
    """A lab string's text in the new language: the lab keeps the backslash of
    an escape it does not know."""
    out = []
    i = 0
    while i < len(text):
        if text[i] == "\\":
            if text[i + 1] in 'ntr0\\"' or text.startswith("u{", i + 1):
                out.append(text[i:i + 2])
            else:
                out.append("\\\\" + text[i + 1])
            i += 2
        elif text[i] == "\ufeff":
            out.append("\\u{feff}")
            i += 1
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


def on_one_line(tokens):
    """An interpolation's tokens without line breaks."""
    for index, token in enumerate(tokens):
        if "\n" in token.space:
            before = tokens[index - 1].text if index else "("
            opens = before in OPEN or token.text in CLOSE
            if token.text in CLOSE and before == ",":
                tokens[index - 1] = Token("mark", "", tokens[index - 1].space)
            token.space = "" if opens else " "
        if token.kind == "end":
            token.space = ""
    return tokens


def render(tokens):
    out = []
    for token in tokens:
        out.append(token.space)
        if token.kind == "format":
            out.append('f"')
            for part in token.parts:
                out.append(part if isinstance(part, str) else "{" + render(part) + "}")
            out.append('"')
        else:
            out.append(token.text)
    return "".join(out)


def is_upper(text):
    return text[:1].isupper()


def contexts(tokens, body_open=None):
    """For each token, the kind of the innermost bracket around it: record,
    block, paren, index, or top. `body_open` is the index of a `{` known to
    open a block."""
    kinds = []
    stack = []
    heads = []
    for index, token in enumerate(tokens):
        if token.kind == "mark" and token.text in CLOSE and stack:
            stack.pop()
            heads = [depth for depth in heads if depth <= len(stack)]
        kinds.append(stack[-1] if stack else "top")
        if token.kind == "name" and token.text in ("if", "while", "match", "for"):
            if not (token.text == "for" and stack and stack[-1] == "index"):
                heads.append(len(stack))
        elif token.kind == "mark" and token.text in OPEN:
            if token.text == "(":
                stack.append("paren")
            elif token.text == "[":
                stack.append("index")
            elif index == body_open:
                stack.append("block")
            elif heads and heads[-1] == len(stack):
                heads.pop()
                stack.append("block")
            else:
                before = tokens[index - 1] if index else None
                record = before is not None and (
                    before.kind == "name" and is_upper(before.text)
                    or before.text == "]" and type_arguments_before(tokens, index - 1))
                stack.append("record" if record else "block")
    return kinds


def type_arguments_before(tokens, close):
    """Whether the `]` at `close` ends the arguments of a capitalised name."""
    depth = 0
    for index in range(close, -1, -1):
        text = tokens[index].text
        if text == "]":
            depth += 1
        elif text == "[":
            depth -= 1
            if depth == 0:
                return index > 0 and tokens[index - 1].kind == "name" \
                    and is_upper(tokens[index - 1].text) and not tokens[index].space
    return False


def matching(tokens, open_index):
    depth = 0
    for index in range(open_index, len(tokens)):
        token = tokens[index]
        if token.kind == "mark":
            if token.text in OPEN:
                depth += 1
            elif token.text in CLOSE:
                depth -= 1
                if depth == 0:
                    return index
    raise SystemExit("port: an unclosed bracket")


def split_definitions(tokens):
    """The top-level items: each a list of tokens, its doc comments first."""
    items = []
    current = []
    depth = 0
    only_comments = True
    for token in tokens:
        at_margin = depth == 0 and (token.space.endswith("\n") or not items and not current)
        closing = token.kind == "mark" and token.text in CLOSE
        if at_margin and not closing and token.kind != "end":
            if token.kind == "comment" and token.text.startswith("//!"):
                if current:
                    items.append(current)
                current, only_comments = [], True
            elif not only_comments or not current:
                if current:
                    items.append(current)
                current, only_comments = [], True
        if token.kind == "mark":
            if token.text in OPEN:
                depth += 1
            elif closing:
                depth -= 1
        if token.kind != "comment":
            only_comments = False
        current.append(token)
    if current:
        items.append(current)
    return items


def head_of(item):
    """The index of the item's first token that is no comment and not `pub`."""
    for index, token in enumerate(item):
        if token.kind != "comment" and token.text != "pub":
            return index
    return len(item)


def parameter_names(item, open_index):
    """The names of the parameters between `(` at open_index and its `)`."""
    close = matching(item, open_index)
    names = []
    depth = 0
    for index in range(open_index, close):
        token = item[index]
        if token.kind == "mark" and token.text in OPEN:
            depth += 1
        elif token.kind == "mark" and token.text in CLOSE:
            depth -= 1
        elif depth == 1 and token.kind == "name" and item[index + 1].text == ":" \
                and item[index - 1].text in ("(", ",", "mut") and token.text != "self":
            names.append(token.text)
    return names, close


class Report:
    def __init__(self):
        self.keywords = {}     # word -> modules
        self.fields = {}       # field -> places renamed
        self.notes = []

    def note(self, text):
        if text not in self.notes:
            self.notes.append(text)


def rename_names(tokens, parameters, kinds, signature, report, module):
    """Renames each parameter `x` to `_x`, puts the spec's field names back,
    and gives new keywords used as names a suffix. `signature` is the range of
    token indices of the parameter list, where `x:` declares a parameter."""
    out = []
    for index, token in enumerate(tokens):
        if token.kind == "format":
            parts = []
            for part in token.parts:
                if isinstance(part, str):
                    parts.append(part)
                else:
                    parts.append(rename_names(
                        part, parameters, contexts(part), range(0), report, module))
            out.append(Token("format", None, token.space, parts))
            continue
        if token.kind != "name":
            out.append(token)
            continue
        before = tokens[index - 1] if index else Token("mark", "", "")
        after = tokens[index + 1] if index + 1 < len(tokens) else Token("mark", "", "")
        text = token.text
        after_dot = before.text == "."
        label = after.text == ":" and before.text not in ("let", "mut") \
            and index not in signature and kinds[index] in ("record", "paren")
        declares = after.text == ":" and not label
        pun = kinds[index] == "record" and before.text in ("{", ",") \
            and after.text in (",", "}")
        in_field = after_dot or pun or label and kinds[index] == "record"
        value = text
        contextual = text in CONTEXTUAL and (
            after_dot or after.text in (",", ")", "in", ".", ":=", "=", "}", "]", ":"))
        if text in NEW_KEYWORDS and (text not in LAB_SYNTAX or contextual):
            report.keywords.setdefault(text, set()).add(module)
            value = KEYWORD_NAMES.get(text, text + "_")
        if text in ATOMS:
            value = ATOMS[text]
        field = text
        if in_field and text in FIELDS:
            field = FIELDS[text]
            report.fields.setdefault(text, set()).add(module)
        elif in_field and text in NEW_KEYWORDS and (text not in LAB_SYNTAX or contextual):
            field = KEYWORD_NAMES.get(text, text + "_")
        if text in parameters and not after_dot and not label:
            value = "_" + text
        if text in BUILTINS and after.text == "(" and not after_dot and text not in parameters:
            value = BUILTINS[text]
        if pun:
            if field != value:
                out.append(Token("name", field + ": " + value, token.space))
            else:
                out.append(Token("name", value, token.space))
        elif after_dot or label:
            out.append(Token("name", field, token.space))
        else:
            out.append(Token("name", value, token.space))
        if declares and text in parameters and index not in signature \
                and before.text in ("let", "mut"):
            report.note(f"{module}: a local `{text}` shadows a parameter")
    return out


def mark_places(tokens, kinds):
    """`mut` before an assignment to a part of a value: `mut xs[i] = v`."""
    inserts = []
    for index, token in enumerate(tokens):
        if token.kind != "mark" or token.text not in ASSIGN or kinds[index] != "block":
            continue
        at = index - 1
        parts = 0
        while at > 0:
            if tokens[at].text == "]":
                depth = 0
                while True:
                    if tokens[at].text == "]":
                        depth += 1
                    elif tokens[at].text == "[":
                        depth -= 1
                        if depth == 0:
                            break
                    at -= 1
                if tokens[at].space:
                    parts = 0
                    break
                at -= 1
                parts += 1
            elif tokens[at].kind in ("name", "number") and tokens[at - 1].text == ".":
                at -= 2
                parts += 1
            else:
                break
        base = tokens[at]
        if parts == 0 or base.kind != "name":
            continue
        before = tokens[at - 1]
        starts = "\n" in base.space or before.text in ("{", "=>")
        if starts and before.text != "mut":
            inserts.append(at)
    for at in reversed(inserts):
        tokens[at:at + 1] = [Token("name", "mut", tokens[at].space),
                             Token("name", tokens[at].text, " ")]
    return tokens


def snake(title):
    words = re.findall(r"[A-Za-z0-9]+", title.replace("'", ""))
    name = "_".join(word.lower() for word in words)
    if not name or name[0].isdigit() or name in NEW_KEYWORDS:
        name = "test_" + name
    return name


def port_import(item, report, module):
    head = head_of(item)
    words = [token.text for token in item[head:] if token.kind != "end"]
    comments = item[:head]
    if words[0] == "use":
        return render(item)
    path = []
    at = 1
    while words[at] != "use":
        path.append(words[at])
        at += 1
    path = "".join(path)
    names = [word for word in words[at + 1:] if word != ","]
    if path.startswith("std."):
        report.note(f"{module}: the import of {path} is left out")
        return ""
    names = [ATOMS.get(name, name) for name in names]
    return render(comments) + item[head].space + import_line(path, names)


def join_clauses(clauses):
    if len(clauses) == 1:
        return render(clauses[0]).strip()
    return " && ".join("(" + render(clause).strip() + ")" for clause in clauses)


def port_law(item, head, report, module, state):
    """`lemma name(ps) requires R ensures E = proof` to
    `law name(ps) requires R holds E by proof`."""
    open_index = next(i for i in range(head, len(item)) if item[i].text == "(")
    parameters, close = parameter_names(item, open_index)
    kinds = contexts(item)
    tokens = rename_names(item, set(parameters), kinds, range(open_index, close), report, module)
    tokens[head] = Token("name", "law", tokens[head].space)
    requires, ensures, proof = [], [], None
    current = None
    depth = 0
    for index in range(close + 1, len(tokens)):
        token = tokens[index]
        if token.kind == "end":
            break
        if depth == 0 and token.kind == "name" and token.text in ("requires", "ensures"):
            current = []
            (requires if token.text == "requires" else ensures).append(current)
            continue
        if depth == 0 and token.text == "=" and tokens[index + 1].kind == "hole":
            proof = tokens[index + 1].text
            break
        if depth == 0 and token.text == "{" and "\n" not in token.space \
                and tokens[index - 1].text != "match" and current is not None \
                and not in_head(tokens, close + 1, index):
            end = matching(tokens, index)
            proof = render(tokens[index:end + 1]).strip()
            break
        if token.kind == "mark" and token.text in OPEN:
            depth += 1
        elif token.kind == "mark" and token.text in CLOSE:
            depth -= 1
        if current is None:
            raise SystemExit(f"port: {module}: a law's clause is not understood")
        current.append(token)
    text = render(tokens[:close + 1])
    if requires:
        text += "\n  requires " + join_clauses(requires)
    text += "\n  holds " + join_clauses(ensures)
    if proof:
        text += "\n  by " + proof
    return text


def in_head(tokens, start, index):
    """Whether the `{` at index opens the block of a match or if whose head
    starts at the same depth after `start`."""
    depth = 0
    pending = 0
    for at in range(start, index):
        token = tokens[at]
        if token.kind == "mark" and token.text in OPEN:
            if depth == 0 and token.text == "{" and pending:
                pending -= 1
            depth += 1
        elif token.kind == "mark" and token.text in CLOSE:
            depth -= 1
        elif depth == 0 and token.text in ("match", "if"):
            pending += 1
    return pending > 0


def port_function(item, head, report, module, state):
    open_index = next(i for i in range(head, len(item)) if item[i].text == "(")
    parameters, close = parameter_names(item, open_index)
    body_open = None
    depth = 0
    for index in range(close + 1, len(item)):
        token = item[index]
        if token.kind == "mark" and token.text in OPEN:
            if depth == 0 and token.text == "{":
                body_open = index
                break
            depth += 1
        elif token.kind == "mark" and token.text in CLOSE:
            depth -= 1
    kinds = contexts(item, body_open)
    tokens = rename_names(item, set(parameters), kinds, range(open_index, close), report, module)
    kept = []
    for index, token in enumerate(tokens):
        if token.text == "let" and token.kind == "name" and index > close \
                and tokens[index + 2].text == ":":
            tokens[index + 1].space = token.space
        else:
            kept.append(token)
    tokens = kept
    kinds = contexts(tokens, body_open)
    tokens = spread_updates(tokens, kinds)
    tokens = mark_places(tokens, contexts(tokens, body_open))
    return render(tokens)


def spread_updates(tokens, kinds):
    for index, token in enumerate(tokens):
        if token.text == ".." and kinds[index] == "record" \
                and tokens[index - 1].text == "{" and tokens[index + 1].text not in ("}",):
            tokens[index] = Token("mark", "...", token.space)
    return tokens


def port_test(item, head, report, module, state):
    title = item[head + 1]
    name = snake(title.text[1:-1])
    while name in state["tests"]:
        name += "_again"
    state["tests"].add(name)
    rest = item[head + 2:]
    uses_disk = rest and rest[0].text == "("
    if uses_disk:
        report.note(f"{module}: the test \"{title.text[1:-1]}\" takes a capability and is left out")
        return ""
    body = [Token("name", "fn", ""), Token("name", "t", " "), Token("mark", "(", ""),
            Token("mark", ")", "")] + rest
    text = port_function(body, 0, report, module, state)
    text = text[len("fn t()"):]
    docs = render(item[:head])
    return f"{docs}{item[head].space}/// {title.text[1:-1]}\ntest {name}{text}"


def port_type(item, head, report, module, state):
    kinds = ["record" if kind == "block" else kind for kind in contexts(item)]
    tokens = rename_names(item, set(), kinds, range(0), report, module)
    public = any(token.text == "pub" for token in item[:head])
    if public:
        for index, token in enumerate(tokens):
            if token.kind == "name" and kinds[index] == "record" \
                    and tokens[index + 1].text == ":" and tokens[index - 1].text in ("{", ","):
                token.text = "pub " + token.text
    return render(tokens)


def imported_modules(tokens):
    modules = []
    for item in split_definitions(tokens):
        head = head_of(item)
        if head < len(item) and item[head].text in ("from", "use"):
            modules.append(item[head + 1].text)
    return modules


def port_module(module, text, report, tables):
    tokens = tokenize(text)
    state = {"tests": set(), "tables": tables, "imports": imported_modules(tokens),
             "module": module}
    pieces = []
    for item in split_definitions(tokens):
        head = head_of(item)
        if head >= len(item) or item[head].kind == "end":
            pieces.append(render(item))
            continue
        word = item[head].text
        if word in ("from", "use"):
            pieces.append(port_import(item, report, module))
        elif word == "lemma":
            pieces.append(port_law(item, head, report, module, state))
        elif word == "fn":
            pieces.append(port_function(item, head, report, module, state))
        elif word == "test":
            pieces.append(port_test(item, head, report, module, state))
        elif word in ("type", "distinct"):
            pieces.append(port_type(item, head, report, module, state))
        elif item[head].kind == "comment":
            pieces.append(render(item))
        else:
            raise SystemExit(f"port: {module}: a definition starting with `{word}` is not understood")
    out = "".join(pieces)
    out = import_members(out, module, tokens, tables, state["imports"], report)
    used = sorted(name for name in INTERIM if re.search(r"\b" + name + r"\(", out))
    if used:
        out = add_import(out, f"use core.interim.{{{', '.join(used)}}}")
    for old, new in FIXES.get(module, []):
        if old not in out:
            raise SystemExit(f"port: {module}: the fix-up for {old!r} finds nothing")
        out = out.replace(old, new)
    return out.rstrip("\n") + "\n"


def import_members(out, module, tokens, tables, imports, report):
    """Adds to the imports the sum members of other modules the module names."""
    used = {token.text for index, token in enumerate(tokens)
            if token.kind == "name" and is_upper(token.text)
            and tokens[index - 1].text != "."}
    wanted = {}
    for name in sorted(used):
        found = tables.members.get(name, {})
        if not found or module in found or "core" in found:
            continue
        if name in tables.types and module in tables.types[name]:
            continue
        sources = [other for other in imports if other in found]
        if not sources:
            sources = sorted(found)
        if len(sources) > 1:
            report.note(f"{module}: `{name}` is a member in {', '.join(sources)}; took {sources[0]}")
        wanted.setdefault(sources[0], []).append(ATOMS.get(name, name))
    for source, names in wanted.items():
        pattern = re.compile(r"^use " + re.escape(source) + r"\.\{([^}]*)\}", re.M | re.S)
        match = pattern.search(out)
        if match:
            have = [name.strip() for name in match.group(1).split(",") if name.strip()]
            names = have + [name for name in names if name not in have]
            out = out[:match.start()] + import_line(source, names) + out[match.end():]
        else:
            out = add_import(out, import_line(source, names))
    return out


def import_line(path, names):
    line = f"use {path}.{{{', '.join(names)}}}"
    if len(line) > 80:
        line = f"use {path}.{{\n  " + ",\n  ".join(names) + ",\n}"
    return line


def add_import(text, line):
    lines = text.split("\n")
    at = 0
    while at < len(lines) and (lines[at].startswith("//!") or not lines[at].strip()):
        at += 1
    lines[at:at] = [line, ""]
    return "\n".join(lines)


# Per-module fix-ups, applied to the ported text: (old, new).
FIXES = {}


class Tables:
    """What every module declares: sum members and their shapes, records'
    fields in order, functions' parameters."""

    def __init__(self):
        self.members = {}     # member -> {module: shape}; shape: atom, tuple size, or field list
        self.records = {}     # record type -> {module: fields}
        self.functions = {}   # function -> {module: parameters}
        self.types = {}       # type -> modules
        for name, shape in (("Some", 1), ("Ok", 1), ("Err", 1), ("None", "atom")):
            self.members[name] = {"core": shape}

    def read(self, module, tokens):
        for item in split_definitions(tokens):
            head = head_of(item)
            if head >= len(item):
                continue
            word = item[head].text
            if word == "fn":
                open_index = next(i for i in range(head, len(item)) if item[i].text == "(")
                names, _ = parameter_names(item, open_index)
                self.functions.setdefault(item[head + 1].text, {})[module] = names
            elif word == "type":
                self.types.setdefault(item[head + 1].text, set()).add(module)
                self.read_type(module, item, head)

    def read_type(self, module, item, head):
        at = next(i for i in range(head, len(item)) if item[i].text == "=") + 1
        if item[at].text == "{":
            self.records.setdefault(item[head + 1].text, {})[module] = fields_of(item, at)
            return
        depth = 0
        for index in range(at, len(item)):
            token = item[index]
            if token.kind == "mark" and token.text in OPEN:
                depth += 1
            elif token.kind == "mark" and token.text in CLOSE:
                depth -= 1
            elif depth == 0 and token.text == "|" and item[index + 1].kind == "name":
                name = item[index + 1].text
                after = item[index + 2] if index + 2 < len(item) else Token('end', '', '')
                if after.text == "{":
                    shape = fields_of(item, index + 2)
                elif after.text == "(" and not after.space:
                    close = matching(item, index + 2)
                    shape = 1
                    inner = 0
                    for k in range(index + 3, close):
                        if item[k].text in OPEN:
                            inner += 1
                        elif item[k].text in CLOSE:
                            inner -= 1
                        elif item[k].text == "," and inner == 0 and k + 1 < close:
                            shape += 1
                else:
                    shape = "atom"
                self.members.setdefault(name, {})[module] = shape

    def shape(self, name, module, imports):
        """A member's shape as `module` sees it, or None."""
        found = self.members.get(name)
        if not found:
            return None
        if module in found:
            return found[module]
        for other in imports:
            if other in found:
                return found[other]
        if len(found) == 1:
            return next(iter(found.values()))
        return None

    def fields(self, name, module, imports):
        shape = self.shape(name, module, imports)
        if isinstance(shape, list):
            return shape
        found = self.records.get(name)
        if not found:
            return None
        if module in found:
            return found[module]
        if len(found) == 1:
            return next(iter(found.values()))
        for other in imports:
            if other in found:
                return found[other]
        return None

    def parameters(self, name, module):
        found = self.functions.get(name)
        if not found:
            return None
        if module in found:
            return found[module]
        if len(found) == 1:
            return next(iter(found.values()))
        return None


def fields_of(item, open_index):
    close = matching(item, open_index)
    names = []
    depth = 0
    for index in range(open_index, close):
        token = item[index]
        if token.kind == "mark" and token.text in OPEN:
            depth += 1
        elif token.kind == "mark" and token.text in CLOSE:
            depth -= 1
        elif depth == 1 and token.kind == "name" and item[index + 1].text == ":" \
                and item[index - 1].text in ("{", ","):
            names.append(token.text)
    return names


def view(module):
    result = subprocess.run(
        ["strata", "view", module, "--proofs"], cwd=LAB,
        capture_output=True, text=True)
    if result.returncode != 0:
        raise SystemExit(f"port: strata view {module}: {result.stderr.strip()}")
    return result.stdout


def main():
    arguments = sys.argv[1:]
    show = "--report" in arguments
    modules = [a for a in arguments if not a.startswith("--")] or MODULES
    os.makedirs(OUT, exist_ok=True)
    report = Report()
    texts = {module: view(module) for module in MODULES}
    tables = Tables()
    for module in MODULES:
        tables.read(module, tokenize(texts[module]))
    for module in modules:
        text = port_module(module, texts[module], report, tables)
        with open(os.path.join(OUT, module + ".st"), "w") as out:
            out.write(text)
    if show:
        print("new keywords used as names (given the suffix `_`):")
        for word in sorted(report.keywords):
            print(f"  {word}: {', '.join(sorted(report.keywords[word]))}")
        print("fields put back to the spec's names:")
        for word in sorted(report.fields):
            print(f"  {word} -> {FIELDS[word]}: {', '.join(sorted(report.fields[word]))}")
        for note in report.notes:
            print("note:", note)


if __name__ == "__main__":
    main()
