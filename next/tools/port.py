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
    "parse_cursor", "sugar", "parse_expressions", "parse",
    "walk", "number", "world", "read", "builtin_keys", "types", "patterns",
    "state", "purity", "infer", "declare", "settle", "elaborate", "laws", "dump",
    "print_scope", "sugar_readers", "layout", "print_expressions", "print",
    "bytes", "sha256", "nodes", "node_writer", "file_layout", "encode",
    "decode", "hashes", "evidence",
    "lab_primitives", "lab_backend",
    "parse_tests", "elaborate_tests", "print_tests", "print_round_trip",
    "samples", "binary_laws", "binary_corpus", "lab_backend_samples",
]

# Lab modules that import each other in a cycle, which the new language
# refuses (SPEC.md 5.7): each group is ported as one module, the first.
MERGED = {"parse_expressions": ["parse_types", "parse_patterns", "parse_statements"]}
MERGED_INTO = {part: whole for whole, parts in MERGED.items() for part in parts}

# Modules of next/compiler-next written by hand, which the script never
# writes: `files` and `main` reach the outside world through core.interim
# where the lab's use std's capabilities.
HAND_WRITTEN = ["files", "main"]

# Lab modules left out: tests and their samples (they read files through
# std.fs.Disk), and the two written by hand.
LEFT_OUT = ["files", "main"]

# The tree's field names put back to the spec's (SPEC.md section 3). Only a
# name in a field's place is renamed: after `.`, as a label, or as a pun.
FIELDS = {
    "typed": "_type", "declared": "_type", "implemented": "_trait",
    "is_pure": "_pure", "blocking": "_blocking", "required": "_requires",
    "held": "_holds", "supervised": "_supervised",
    "decreasing": "_decreases", "assumed": "_assumed", "once": "_once",
    "proven": "_law", "used": "_law",
}
# `AtComptime` stays: tree already has a member `Comptime` (the expression
# `Comptime { value }`), and one module can't hold two members of a name.
ATOMS = {}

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

# Lab builtins whose core function gives another type: the conversion that
# wraps each call.
WRAPPED = {"byte_at": "Int"}

# Lab builtins whose core function has another name.
BUILTINS = {"print": "print_line", "chr": "String.from_code_point",
            "to_string": "Display.text", "byte_slice": "slice"}

INTERIM = {"print_line", "read_file", "read_bytes", "list_folder", "is_folder", "file_exists"}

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
    raise RuntimeError("port: an unclosed bracket " + render(tokens[max(0,open_index-30):open_index+10]))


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


def before_comments(tokens, index):
    """The token before the one at index, comments passed over."""
    index -= 1
    while tokens[index].kind == "comment":
        index -= 1
    return tokens[index]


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
                and before_comments(item, index).text in ("(", ",", "mut") and token.text != "self":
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
        qualifies = text in MODULES and after.text == "." and index + 2 < len(tokens) \
            and is_upper(tokens[index + 2].text)
        if text in parameters and not after_dot and not label and not qualifies:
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
    path = MERGED_INTO.get(path, path)
    if path == module:
        return ""
    if path.startswith("std."):
        report.note(f"{module}: the import of {path} is left out")
        return render(comments)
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
    tokens = spread_updates(tokens, contexts(tokens))
    state["kinds"] = {id(token): kind for token, kind in zip(tokens, contexts(tokens))}
    tokens = settle_shapes(tokens, state, report)
    requires, ensures, proof = [], [], None
    current = None
    depth = 0
    for index in range(close + 1, len(tokens)):
        token = tokens[index]
        if token.kind == "end":
            break
        if depth == 0 and token.kind == "name" and token.text in ("requires", "ensures", "decreases") \
                and "\n" in token.space:
            current = []
            if token.text == "decreases":
                report.note(f"{module}: the law `{tokens[head + 1].text}` loses its `decreases`")
            else:
                (requires if token.text == "requires" else ensures).append(current)
            continue
        if depth == 0 and token.text == "=" and tokens[index + 1].kind == "hole":
            proof = tokens[index + 1].text
            break
        if depth == 0 and token.text == "{" and "\n" not in token.space \
                and tokens[index - 1].text != "match" and current is not None \
                and not in_head(tokens, close + 1, index):
            end = matching(tokens, index)
            proof = render(with_else(tokens[index:end + 1])).strip()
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


def with_else(tokens):
    """A proof's `if` takes an `else` (SPEC.md 8.4): an empty one is added."""
    index = 0
    while index < len(tokens):
        if tokens[index].kind == "name" and tokens[index].text == "if":
            depth = 0
            at = index + 1
            while not (tokens[at].text == "{" and depth == 0):
                if tokens[at].kind == "mark" and tokens[at].text in OPEN:
                    depth += 1
                elif tokens[at].kind == "mark" and tokens[at].text in CLOSE:
                    depth -= 1
                at += 1
            close = matching(tokens, at)
            if close + 1 >= len(tokens) or tokens[close + 1].text != "else":
                tokens[close + 1:close + 1] = [Token("name", "else", " "), Token("mark", "{", " "),
                                               Token("mark", "}", "")]
        index += 1
    return tokens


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
    declared = set(range(open_index, close))
    parameters = set(parameters)
    # a lambda's typed parameters are named ones too: `(text: String) -> …`
    for index in range(close + 1, len(item)):
        if item[index].text == "(" and item[index].kind == "mark":
            end = matching(item, index)
            if end + 1 < len(item) and item[end + 1].text == "->":
                names, _ = parameter_names(item, index)
                if names and body_open is not None and index > body_open \
                        and item[index - 1].text in ("=", ":=", "(", ",", "=>", "{"):
                    parameters |= set(names)
                    declared |= set(range(index, end))
    tokens = rename_names(item, parameters, kinds, declared, report, module)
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
    state["kinds"] = {id(token): kind for token, kind in zip(tokens, contexts(tokens, body_open))}
    tokens = settle_shapes(tokens, state, report)
    tokens = typed_collections(tokens)
    tokens = group_handlers(tokens)
    tokens = hoist_overlaps(tokens, body_open, state, report)
    return render(tokens)


def field_name(field):
    if field in FIELDS:
        return FIELDS[field]
    if field in NEW_KEYWORDS and field not in LAB_SYNTAX:
        return KEYWORD_NAMES.get(field, field + "_")
    return field


def top_items(tokens, open_index, close):
    """The ranges of the comma-separated items between two brackets."""
    items = []
    start = open_index + 1
    depth = 0
    for index in range(open_index + 1, close):
        token = tokens[index]
        if token.kind == "mark" and token.text in OPEN:
            depth += 1
        elif token.kind == "mark" and token.text in CLOSE:
            depth -= 1
        elif depth == 0 and token.text == ",":
            items.append((start, index))
            start = index + 1
    if start < close:
        items.append((start, close))
    return items


def settle_shapes(tokens, state, report):
    """What needs the declarations: a member named bare in a pattern gets its
    payload (`Some` to `Some(_)`), a call's spread is written out, a record
    literal's fields go in the declared order, `xs[..n]` is `xs[0..n]`, and
    a wrapped builtin is wrapped."""
    tables, module, imports = state["tables"], state["module"], state["imports"]
    for token in tokens:
        if token.kind == "format":
            token.parts = [part if isinstance(part, str) else settle_shapes(part, state, report)
                           for part in token.parts]
    # spreads and field order, innermost first
    index = len(tokens) - 1
    while index >= 0:
        token = tokens[index]
        if token.text == "(" and not token.space and index and tokens[index - 1].kind == "name":
            close = matching(tokens, index)
            items = top_items(tokens, index, close)
            name = tokens[index - 1].text
            method = index > 1 and tokens[index - 2].text == "."
            if name in ("String.from_code_point",):
                tokens.insert(close + 1, Token("name", "or", " "))
                tokens.insert(close + 2, Token("string", '""', " "))
            if name in WRAPPED and not method:
                tokens.insert(close + 1, Token("mark", ")", ""))
                space = tokens[index - 1].space
                tokens[index - 1].space = ""
                tokens[index - 1:index - 1] = [Token("name", WRAPPED[name], space), Token("mark", "(", "")]
                index -= 1
                continue
            if items and tokens[items[-1][0]].text == "...":
                start, end = items[-1]
                parameters = None if method else tables.parameters(name, module, imports)
                value = render(tokens[start + 1:end]).strip()
                if parameters is None or not re.fullmatch(r"[A-Za-z_][A-Za-z_0-9.]*", value):
                    report.note(f"{module}: the spread in a call of `{name}` is not written out")
                else:
                    rest = parameters[len(items) - 1:]
                    text = ", ".join(f"{value}.{field_name(field)}" for field in rest)
                    tokens[start:end] = [Token("name", text, tokens[start].space)]
        elif token.text == "{" and index and tokens[index - 1].kind == "name" \
                and is_upper(tokens[index - 1].text) and state["kinds"].get(id(tokens[index + 1]), "record") == "record":
            close = matching(tokens, index)
            fields = tables.fields(tokens[index - 1].text, module, imports)
            items = top_items(tokens, index, close)
            labels = [tokens[start].text.split(":")[0] for start, end in items]
            if items and tokens[items[0][0]].text == "...":
                items = items[1:]
                labels = labels[1:]
            if fields and len(items) > 1 and all(tokens[start].kind == "name" for start, end in items):
                order = [field_name(field) for field in fields]
                if all(label in order for label in labels):
                    wanted = sorted(range(len(items)), key=lambda k: order.index(labels[k]))
                    if wanted != list(range(len(items))):
                        texts = [tokens[start:end] for start, end in items]
                        spaces = [tokens[start].space for start, end in items]
                        new = []
                        for place, k in enumerate(wanted):
                            piece = texts[k]
                            piece[0].space = spaces[place]
                            new.extend(piece)
                            if place + 1 < len(wanted):
                                new.append(Token("mark", ",", ""))
                        tokens[items[0][0]:items[-1][1]] = new
        index -= 1
    out = []
    for index, token in enumerate(tokens):
        out.append(token)
        if token.kind != "name" or not is_upper(token.text):
            if token.text == "[" and not token.space and index + 1 < len(tokens) \
                    and tokens[index + 1].text == "..":
                out.append(Token("number", "0", ""))
            if token.text == "]" and tokens[index - 1].text == ".." and tokens[index - 1].kind == "mark":
                # `xs[a..]` is `xs[a..len(xs)]`
                depth = 0
                at = index
                while True:
                    if tokens[at].kind == "mark" and tokens[at].text in CLOSE:
                        depth += 1
                    elif tokens[at].kind == "mark" and tokens[at].text in OPEN:
                        depth -= 1
                        if depth == 0:
                            break
                    at -= 1
                start = at - 1
                while start > 0 and tokens[start - 1].text == "." and tokens[start - 2].kind == "name":
                    start -= 2
                if tokens[start].kind != "name" or tokens[start - 1].text in (".", ")", "]"):
                    report.note(f"{module}: an open slice of a value that is no place")
                else:
                    receiver = render(tokens[start:at]).strip()
                    out[-1:-1] = [Token("name", f"len({receiver})", "")]
            continue
        before = tokens[index - 1].text if index else ""
        after = tokens[index + 1] if index + 1 < len(tokens) else Token("end", "", "")
        if before == "." and index >= 3 and tokens[index - 2].text in MODULES \
                and tokens[index - 3].text == "is" and after.text not in ("(", "{"):
            shape = tables.members.get(token.text, {}).get(tokens[index - 2].text)
            if isinstance(shape, int):
                token.text += "(" + ", ".join(["_"] * shape) + ")"
            elif isinstance(shape, list):
                tokens[index - 2].text = "(" + tokens[index - 2].text
                token.text += " { .. })"
            continue
        if before == "." or after.text in ("(", "{", "[", ".") and not (after.text == "{" and after.space and before == "is"):
            if not (after.text == "{" and before == "is"):
                continue
        pattern = before == "is" or after.text in ("=>", "|") and before in ("{", ",", "|", "(") \
            or before == "|" and after.text in ("=>", "|")
        if not pattern:
            continue
        shape = tables.shape(token.text, module, imports)
        if isinstance(shape, int):
            token.text += "(" + ", ".join(["_"] * shape) + ")"
        elif isinstance(shape, list):
            token.text += " { .. }"
            if before == "is":
                token.text = "(" + token.text + ")"
    return out


OPERATORS = set("+ - * / % == != < > <= >= && || |> .. ..= ** << >> & ^ | ==> <=>".split())


def group_handlers(tokens):
    """`x or d + y` is refused in the new language (SPEC.md 2.9): the lab reads
    it as `(x or d) + y`, which is what is written."""
    for token in tokens:
        if token.kind == "format":
            token.parts = [part if isinstance(part, str) else group_handlers(part)
                           for part in token.parts]
    index = len(tokens) - 1
    while index > 0:
        token = tokens[index]
        if token.kind == "name" and token.text in ("or", "except") and index + 1 < len(tokens) \
                and tokens[index + 1].text != "{" and tokens[index - 1].text != ".":
            end = index + 1
            if tokens[end].text == "-":
                end += 1
            if tokens[end].kind == "mark" and tokens[end].text in OPEN:
                end = matching(tokens, end)
            elif tokens[end].kind == "name" and tokens[end].text in ("return", "break", "continue"):
                index -= 1
                continue
            end += 1
            while end < len(tokens):
                if tokens[end].text in ("(", "[") and not tokens[end].space:
                    end = matching(tokens, end) + 1
                elif tokens[end].text == "." and end + 1 < len(tokens):
                    end += 2
                else:
                    break
            if end < len(tokens) and tokens[end].kind == "mark" and tokens[end].text in OPERATORS:
                start = index - 1
                while start > 0:
                    text = tokens[start].text
                    if tokens[start].kind == "mark" and text in (")", "]"):
                        depth = 0
                        while True:
                            if tokens[start].kind == "mark" and tokens[start].text in CLOSE:
                                depth += 1
                            elif tokens[start].kind == "mark" and tokens[start].text in OPEN:
                                depth -= 1
                                if depth == 0:
                                    break
                            start -= 1
                        if tokens[start].space or tokens[start - 1].kind != "name" \
                                and tokens[start - 1].text not in (")", "]"):
                            break
                        start -= 1
                    elif tokens[start].kind == "mark" and text in ("!", "?") and not tokens[start].space:
                        start -= 1
                    elif tokens[start - 1].text == "." :
                        start -= 2
                    else:
                        break
                space = tokens[start].space
                tokens[start].space = ""
                tokens.insert(end, Token("mark", ")", ""))
                tokens.insert(start, Token("mark", "(", space))
        index -= 1
    return tokens


def typed_collections(tokens):
    """The lab's `Dict[K, V] {}` as `Dict {}`: `x := Dict[K, V] {}` becomes
    `x: Dict[K, V] = Dict {}`, and elsewhere the place gives the type."""
    index = 0
    while index < len(tokens):
        token = tokens[index]
        if token.kind == "name" and token.text in ("Dict", "Set") \
                and tokens[index + 1].text == "[" and tokens[index - 1].text != "->":
            close = matching(tokens, index + 1)
            if tokens[close + 1].text == "{":
                arguments = tokens[index + 1:close + 1]
                del tokens[index + 1:close + 1]
                if tokens[index - 1].text == ":=" and tokens[index - 2].kind == "name":
                    tokens[index - 1] = Token("mark", "=", " ")
                    tokens[index - 1:index - 1] = [Token("mark", ":", ""), Token("name", token.text, " ")] + arguments
        index += 1
    return tokens


def name_roots(tokens):
    return {token.text for index, token in enumerate(tokens)
            if token.kind == "name" and (index == 0 or tokens[index - 1].text != ".")}


def format_roots(tokens):
    roots = name_roots(tokens)
    for token in tokens:
        if token.kind == "format":
            for part in token.parts:
                if not isinstance(part, str):
                    roots |= format_roots(part)
    return roots


CONTINUES = {"else", "or", "except", "requires", "ensures", "invariant", "decreases", "where"}


def hoist_overlaps(tokens, body_open, state, report):
    """A `mut` argument can't overlap another argument of its call (SPEC.md
    6.11): the other argument is bound first, in a local named for the
    parameter it fills."""
    tables, module = state["tables"], state["module"]
    rounds = 0
    skipped = set()
    while True:
        rounds += 1
        if rounds > 400:
            raise SystemExit(f"port: {module}: hoisting does not end")
        found = find_overlap(tokens, skipped)
        if found is None:
            return tokens
        call_start, open_index, start, end, callee, place = found
        kinds = contexts(tokens, body_open)
        # the innermost block around the call
        depth = 0
        block = None
        for index in range(call_start - 1, -1, -1):
            token = tokens[index]
            if token.kind == "mark" and token.text in CLOSE:
                depth += 1
            elif token.kind == "mark" and token.text in OPEN:
                if depth == 0 and token.text == "{" and (index == body_open or kinds[index + 1] == "block"):
                    block = index
                    break
                if depth > 0:
                    depth -= 1
        if block is None:
            report.note(f"{module}: an overlapping argument of `{callee}` is outside any block")
            skipped.add(id(tokens[open_index]))
            continue
        statement = block + 1
        arm = False
        depth = 0
        for index in range(block + 1, call_start + 1):
            token = tokens[index]
            if depth == 0:
                if token.text == "=>":
                    statement, arm = index + 1, True
                elif token.text == "," :
                    statement, arm = index + 1, False
                elif "\n" in token.space and not (
                        token.kind == "mark" and token.text not in ("(", "[", "{", "!", "-")
                        or token.kind == "name" and token.text in CONTINUES):
                    statement, arm = index, False
            if token.kind == "mark" and token.text in OPEN:
                depth += 1
            elif token.kind == "mark" and token.text in CLOSE:
                depth -= 1
        if tokens[statement].text in ("while",):
            report.note(f"{module}: an overlapping argument of `{callee}` in a loop's head stays")
            skipped.add(id(tokens[open_index]))
            continue
        parameters = tables.parameters(callee, module, state['imports']) if callee else None
        base = "value"
        if parameters and place < len(parameters):
            base = parameters[place]
        if base in NEW_KEYWORDS or base in FIELDS:
            base = base + "_value"
        used = format_roots(tokens) | {token.text for token in tokens if token.kind == "name"}
        name = base
        count = 1
        while name in used or "_" + name in used:
            count += 1
            name = f"{base}_{count}"
        argument = tokens[start:end]
        first_space = argument[0].space
        argument[0].space = " "
        indent = ""
        for index in range(statement, -1, -1):
            if "\n" in tokens[index].space:
                indent = tokens[index].space.split("\n")[-1]
                break
        tokens[start:end] = [Token("name", name, first_space)]
        if arm:
            # wrap the arm's value in a block
            depth = 0
            stop = statement
            for index in range(statement, len(tokens)):
                token = tokens[index]
                if token.kind == "mark" and token.text in OPEN:
                    depth += 1
                elif token.kind == "mark" and token.text in CLOSE:
                    if depth == 0:
                        stop = index
                        break
                    depth -= 1
                elif depth == 0 and token.text == ",":
                    stop = index
                    break
            tokens[stop:stop] = [Token("mark", "}", "\n" + indent)]
            body_space = tokens[statement].space
            tokens[statement].space = "\n" + indent + "  "
            tokens[statement:statement] = [Token("mark", "{", body_space),
                                           Token("name", name, "\n" + indent + "  "),
                                           Token("mark", ":=", " ")] + argument
        else:
            lead = tokens[statement].space
            if "\n" not in lead:
                # the block's first statement, on the line of its `{`
                tokens[statement].space = "\n" + indent + "  "
                tokens[statement:statement] = [Token("name", name, "\n" + indent + "  "),
                                               Token("mark", ":=", " ")] + argument
            else:
                tokens[statement].space = "\n" + indent
                tokens[statement:statement] = [Token("name", name, lead), Token("mark", ":=", " ")] + argument
        if body_open is not None and statement <= body_open:
            raise SystemExit(f"port: {module}: hoisting before a body")


def find_overlap(tokens, skipped):
    """The first call with a `mut` argument that another argument overlaps:
    where the call starts, its `(`, the other argument's range, the callee's
    name and the argument's place among the parameters."""
    closes = {}
    stack = []
    for index, token in enumerate(tokens):
        if token.kind == "mark" and token.text in OPEN:
            stack.append(index)
        elif token.kind == "mark" and token.text in CLOSE:
            closes[stack.pop()] = index
    for index, token in enumerate(tokens):
        if token.kind != "mark" or token.text != "(" or token.space or index == 0 \
                or id(token) in skipped:
            continue
        callee = tokens[index - 1]
        if callee.kind != "name":
            continue
        close = closes[index]
        if not any(tokens[k].text == "mut" for k in range(max(0, index - 6), close)):
            continue
        items = top_items(tokens, index, close)
        muts = []
        call_start = index - 1
        method = index > 1 and tokens[index - 2].text == "."
        receiver = False
        if method:
            # the receiver's chain: names and dots back to a `mut`
            at = index - 2
            while at > 0 and tokens[at].text == "." and tokens[at - 1].kind == "name":
                at -= 2
            if tokens[at].text == "mut" and tokens[at].kind == "name":
                muts.append(tokens[at + 1].text)
                call_start = at
                receiver = True
            else:
                call_start = at + 1
        for start, end in items:
            if tokens[start].text == "mut" and tokens[start].kind == "name" and start + 1 < end:
                muts.append(tokens[start + 1].text)
        if not muts:
            continue
        for place, (start, end) in enumerate(items):
            if tokens[start].text == "mut" and tokens[start].kind == "name":
                continue
            if end - start == 1 and tokens[start].kind in ("number", "string"):
                continue
            if format_roots(tokens[start:end]) & set(muts):
                name = None if method else callee.text
                return call_start, index, start, end, name, place + (1 if receiver else 0)
    return None


def spread_updates(tokens, kinds):
    for index, token in enumerate(tokens):
        if token.text == ".." and kinds[index] == "record" \
                and tokens[index - 1].text == "{" and tokens[index + 1].text not in ("}",):
            tokens[index] = Token("mark", "...", token.space)
    return tokens


def port_test(item, head, report, module, state):
    title = item[head + 1]
    name = snake(title.text[1:-1])
    tables = state["tables"]
    if state["module"] in tables.functions.get(name, {}) or name in state["laws"]:
        name = "test_" + name
    while name in state["tests"]:
        name += "_again"
    state["tests"].add(name)
    rest = item[head + 2:]
    if rest and rest[0].text == "(" and rest[1].text == ")":
        rest[2].space = rest[0].space
        rest = rest[2:]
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
            before = index - 1
            while tokens[before].kind == "comment":
                before -= 1
            if token.kind == "name" and kinds[index] == "record" \
                    and tokens[index + 1].text == ":" and tokens[before].text in ("{", ","):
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
    laws = {item[head_of(item) + 1].text for item in split_definitions(tokens)
            if head_of(item) < len(item) and item[head_of(item)].text == "lemma"}
    state = {"tests": set(), "laws": laws, "tables": tables, "imports": imported_modules(tokens),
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
    # `m.name` where `name` is imported from `m` is `name`: the printer writes
    # it so, and `use m` would then be used nowhere.
    imported = [(match.group(1), [name.strip() for name in match.group(2).split(",") if name.strip()])
                for match in re.finditer(r"^use ([a-z_]+)\.\{([^}]*)\}", out, re.M)]
    chunks = re.split(r"(\n\n(?=\S))", out)
    for index, chunk in enumerate(chunks):
        if chunk.startswith("use "):
            continue
        for other, names in imported:
            if re.search(r"(?<![.\w])_?" + other + r"\b(?!\.)", chunk):
                continue
            for name in names:
                chunk = re.sub(r"(?<![.\w])" + other + r"\." + name + r"\b", name, chunk)
        chunks[index] = chunk
    out = "".join(chunks)
    for other in qualifiers(tokens, module):
        if re.search(r"(?<![.\w])" + other + r"\.\w", out):
            out = add_import(out, f"use {other}")
    used = sorted(name for name in INTERIM
                  if re.search(r"(?<![.\w])" + name + r"\(", out)
                  and module not in tables.functions.get(name, {})
                  and not re.search(r"^use [a-z_.]+\.\{[^}]*\b" + name + r"\b", out, re.M | re.S))
    if used:
        out = add_import(out, f"use core.interim.{{{', '.join(used)}}}")
    out = without_unused_imports(out)
    for old, new in FIXES.get(module, []):
        if old not in out:
            raise SystemExit(f"port: {module}: the fix-up for {old!r} finds nothing")
        out = out.replace(old, new)
    return out.rstrip("\n") + "\n"


def qualifiers(tokens, module):
    """The modules the text names as `module.name` without importing them
    whole: the lab reaches them through any import."""
    whole = set()
    found = []
    for item in split_definitions(tokens):
        head = head_of(item)
        if head < len(item) and item[head].text == "use":
            whole.add(item[head + 1].text)
            continue
        item = flat(item)
        variables = {token.text for index, token in enumerate(item[:-1])
                     if token.kind == "name" and item[index + 1].text != "."
                     and item[index - 1].text != "."} if len(item) > 1 else set()
        for index, token in enumerate(item[:-2]):
            if token.kind == "name" and token.text in MODULES and token.text != module \
                    and item[index + 1].text == "." and item[index + 2].kind == "name" \
                    and (index == 0 or item[index - 1].text != ".") \
                    and (token.text not in variables or is_upper(item[index + 2].text)) \
                    and token.text not in found:
                found.append(token.text)
    return [other for other in found if other not in whole]


def flat(tokens):
    """The tokens with each format string's interpolations in its place."""
    out = []
    for token in tokens:
        if token.kind == "format":
            for part in token.parts:
                if not isinstance(part, str):
                    out.append(Token("mark", "(", ""))
                    out.extend(flat(part))
                    out.append(Token("mark", ")", ""))
        else:
            out.append(token)
    return out


def import_members(out, module, tokens, tables, imports, report):
    """Adds to the imports the sum members of other modules the module names."""
    used = {token.text for index, token in enumerate(tokens)
            if token.kind == "name" and is_upper(token.text)
            and tokens[index - 1].text != "."}
    wanted = {}
    imported = set()
    for item in split_definitions(tokens):
        head = head_of(item)
        if head < len(item) and item[head].text == "from":
            imported |= {token.text for token in item[head + 2:] if token.kind == "name"}
    for name in sorted(used - imported):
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


def without_unused_imports(text):
    """The text without the imported names it never uses: the new language
    refuses an import used nowhere."""
    tokens = flat(tokenize(text))
    counts = {}
    for index, token in enumerate(tokens):
        if token.kind == "name":
            counts[token.text] = counts.get(token.text, 0) + 1
    pattern = re.compile(r"^use ([a-z_.]+)\.\{([^}]*)\}\n", re.M)

    def kept(match):
        names = [name.strip() for name in match.group(2).split(",") if name.strip()]
        names = [name for name in names if counts.get(name, 0) > 1]
        if not names:
            return ""
        return import_line(match.group(1), names) + "\n"
    text = pattern.sub(kept, text)
    return re.sub(r"\n{3,}", "\n\n", text)


def add_import(text, line):
    lines = text.split("\n")
    at = 0
    while at < len(lines) and (lines[at].startswith("//!") or not lines[at].strip()):
        at += 1
    lines[at:at] = [line, ""]
    return "\n".join(lines)


# Per-module fix-ups, applied to the ported text: (old, new).
FIXES = {
    "parse_tests": [
        # `Ok(x)` alone has no error type to take.
        ("  without_positions(debug(Ok(_written)))",
         "  wrapped: Result[WrittenExpression, ParseError] = Ok(_written)\n"
         "  without_positions(debug(wrapped))"),
        # `name` is sugar's function here.
        ("""  for name in names {
    if ends_with(name, ".st") {
      text := read_file("../examples/" + name) except ""
      problem := problem_of(text)
      if text == "" || problem != "" {
        mut problems.push(f"{name}:{problem}")""",
         """  for sample in names {
    if ends_with(sample, ".st") {
      text := read_file("../examples/" + sample) except ""
      problem := problem_of(text)
      if text == "" || problem != "" {
        mut problems.push(f"{sample}:{problem}")"""),
    ],
}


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

    def parameters(self, name, module, imports=()):
        found = self.functions.get(name)
        if not found:
            return None
        if module in found:
            return found[module]
        for other in imports:
            if other in found:
                return found[other]
        if len({tuple(names) for names in found.values()}) == 1:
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
                and before_comments(item, index).text in ("{", ","):
            names.append(token.text)
    return names


def merged_view(module):
    """A module's lab text; for a merged group, the texts of its modules as
    one: the first's, then the others' definitions, the imports together."""
    if module not in MERGED:
        return view(module)
    group = [module] + MERGED[module]
    docs, imports, bodies = [], {}, []
    order = []
    seen = {}
    for part in group:
        tokens = tokenize(view(part))
        for item in split_definitions(tokens):
            head = head_of(item)
            if head >= len(item) or item[head].kind == "end":
                continue
            word = item[head].text
            if item[head].kind == "comment" or word in ("from", "use"):
                for token in item[:head]:
                    if token.text.startswith("//!"):
                        docs.append(token.text)
            if word == "from":
                words = [token.text for token in item[head:] if token.kind != "end"]
                at = words.index("use")
                path = "".join(words[1:at])
                if path in group:
                    continue
                if path not in imports:
                    imports[path] = []
                    order.append(path)
                imports[path] += [name for name in words[at + 1:] if name != "," and name not in imports[path]]
            elif word == "use":
                path = item[head + 1].text
                if path not in group and ("use", path) not in order:
                    order.append(("use", path))
            elif item[head].kind != "comment":
                name = item[head + 1].text
                if name in seen and word in ("fn", "type"):
                    raise SystemExit(f"port: {name} is in both {seen[name]} and {part}")
                seen[name] = part
                bodies.append(render(item).strip("\n"))
    lines = docs + [""]
    for path in order:
        if isinstance(path, tuple):
            lines += [f"use {path[1]}", ""]
        else:
            lines += [f"from {path} use {', '.join(imports[path])}", ""]
    return "\n".join(lines) + "\n" + "\n\n".join(bodies) + "\n"


def without_disk(text):
    """The lab's `Disk` capability as core.interim's functions: the tests
    read the samples through it."""
    text = re.sub(r"\(disk: Disk\)", "()", text)
    text = re.sub(r"\bdisk: Disk, ", "", text)
    text = re.sub(r"\n[ ]*disk: Disk,(?=\n)", "", text)
    text = re.sub(r"\(disk, ", "(", text)
    text = re.sub(r"\(disk\)", "()", text)
    text = re.sub(r"\n[ ]*disk,(?=\n)", "", text)
    text = re.sub(r"\bdisk\.read_bytes\(([^\n]*)\) except \[\]",
                  r"map(read_bytes(\1) except [], byte -> Int(byte))", text)
    for method, function in (("read", "read_file"), ("read_bytes", "read_bytes"), ("list", "list_folder"),
                             ("is_dir", "is_folder"), ("exists", "file_exists")):
        text = re.sub(r"\bdisk\." + method + r"\(", function + "(", text)
    if re.search(r"\bdisk\b", text):
        raise SystemExit("port: a use of `disk` is not understood: "
                         + re.search(r".*\bdisk\b.*", text).group(0))
    return text


def view(module):
    text = lab_view(module)
    if re.search(r"^from std\.fs use Disk", text, re.M):
        text = without_disk(text)
    return text


def lab_view(module):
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
    texts = {module: merged_view(module) for module in MODULES}
    tables = Tables()
    for module in MODULES:
        tables.read(module, tokenize(texts[module]))
    for module in modules:
        if module in HAND_WRITTEN or module not in MODULES:
            raise SystemExit(f"port: {module} is not a module the script writes")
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
