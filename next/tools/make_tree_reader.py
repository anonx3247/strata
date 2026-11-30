#!/usr/bin/env python3
"""Writes next/backend-trial/tree_reader.st: for each type of compiler-next's
tree.st, and the stored packages of program.st, a function that reads a value
of it from a `Literal` (the lab's `debug` text read back). Fields are read by
their order, which the port keeps, so a field the port renamed still reads."""
import os
import re

here = os.path.dirname(os.path.abspath(__file__))
source = os.path.join(here, "..", "compiler-next")
target = os.path.join(here, "..", "backend-trial", "tree_reader.st")

text = open(os.path.join(source, "tree.st")).read()
text += """
pub type Package = { pub name: String, pub modules: List[PackageModule] }

pub type PackageModule = { pub path: ModulePath, pub module: Module }
"""
text = re.sub(r"(?m)^\s*//.*\n", "", text)


def split_top(body):
    """`body` split at the commas outside brackets."""
    parts, depth, current = [], 0, ""
    for char in body:
        if char in "[({":
            depth += 1
        if char in "])}":
            depth -= 1
        if char == "," and depth == 0:
            parts.append(current.strip())
            current = ""
        else:
            current += char
    if current.strip():
        parts.append(current.strip())
    return parts


def fields_of(body):
    """The (name, type) pairs of a record body without its braces."""
    found = []
    for part in split_top(body):
        name, kind = part.split(":", 1)
        found.append((re.sub(r"^pub\s+", "", name.strip()), kind.strip()))
    return found


counter = [0]


def snake(name):
    """`ModulePath` as `module_path`."""
    return re.sub(r"(?<!^)(?=[A-Z])", "_", name).lower()


def fresh(stem):
    counter[0] += 1
    return f"{stem}_{counter[0]}"


def reading(kind, value, integers):
    """An expression that reads a value of the type `kind` from the literal `value`."""
    kind = kind.strip()
    if kind in integers:
        return f"number_of({value})"
    if kind == "String":
        return f"text_of({value})"
    if kind == "Bool":
        return f"truth_of({value})"
    inner = re.match(r"(\w+)\[(.*)\]$", kind)
    if inner and inner.group(1) == "List":
        item = fresh("item")
        return f"items_of({value}).map({item} -> {reading(inner.group(2), item, integers)})"
    if inner and inner.group(1) == "Option":
        return f"read_option_{optional(inner.group(2), integers)}({value})"
    if inner and inner.group(1) == "Dict":
        key, held = split_top(inner.group(2))
        pair = fresh("pair")
        return f"dict(pairs_of({value}).map({pair} -> ({reading(key, f'{pair}.0', integers)}, {reading(held, f'{pair}.1', integers)})))"
    return f"read_{snake(kind)}({value})"


optionals = {}


def optional(kind, integers):
    """The name stem of the reader of `Option[kind]`, made once."""
    stem = snake(re.sub(r"\W", "", kind))
    if stem not in optionals:
        optionals[stem] = None
        optionals[stem] = (kind, reading(kind, "part_of(_literal, 0)", integers))
    return stem


blocks = re.split(r"(?m)^pub type ", text)[1:]
integers = {"Int"}
parsed = []
for block in blocks:
    name, body = block.split("=", 1)
    name, body = name.strip(), body.strip()
    if re.match(r"Int\s+where", body) or body == "Int":
        integers.add(name)
        continue
    parsed.append((name, body))

out = [
    "//! Stored packages read from literals: written by next/tools/make_tree_reader.py from compiler-next's tree.st. A bridge, until the front end runs in the new language.",
    "",
    "use literal.{Literal, number_of, text_of, truth_of, items_of, pairs_of, name_of_literal, part_of}",
    "",
]
imports = set()
functions = []
for name, body in parsed:
    imports.add(name)
    lines = [f"pub fn read_{snake(name)}(_literal: Literal) -> {name} {{"]
    if body.startswith("{"):
        fields = fields_of(body.strip()[1:-1])
        given = ", ".join(f"{field}: {reading(kind, f'part_of(_literal, {index})', integers)}" for index, (field, kind) in enumerate(fields))
        lines.append(f"  {name} {{ {given} }}")
    else:
        members = [member.strip() for member in re.split(r"(?m)^\s*\|", body) if member.strip()]
        lines.append("  name := name_of_literal(_literal)")
        first = True
        last = None
        for member in members:
            record = re.match(r"(\w+)\s*\{(.*)\}$", member, re.S)
            wrapper = re.match(r"(\w+)\((.*)\)$", member, re.S)
            if record:
                member_name = record.group(1)
                fields = fields_of(record.group(2))
                given = ", ".join(f"{field}: {reading(kind, f'part_of(_literal, {index})', integers)}" for index, (field, kind) in enumerate(fields))
                made = f"{member_name} {{ {given} }}"
            elif wrapper:
                member_name = wrapper.group(1)
                kinds = split_top(wrapper.group(2))
                made = f"{member_name}(" + ", ".join(reading(kind, f"part_of(_literal, {index})", integers) for index, kind in enumerate(kinds)) + ")"
            else:
                member_name = member
                made = member_name
            imports.add(member_name)
            if last is not None:
                lines.append(f"  {'if' if first else '} else if'} name == \"{last[0]}\" {{")
                lines.append(f"    {last[1]}")
                first = False
            last = (member_name, made)
        if first:
            lines.append(f"  {last[1]}")
        else:
            lines.append("  } else {")
            lines.append(f"    {last[1]}")
            lines.append("  }")
    lines.append("}")
    functions.append("\n".join(lines))

for stem, (kind, read) in optionals.items():
    functions.append(
        f"fn read_option_{stem}(_literal: Literal) -> Option[{'Int' if kind in integers else kind}] {{\n"
        f"  if name_of_literal(_literal) == \"Some\" {{\n    Some({read})\n  }} else {{\n    None\n  }}\n}}"
    )

tree_names = sorted(name for name in imports if name not in ("Package", "PackageModule"))
out.append("use tree.{" + ", ".join(tree_names) + "}")
out.append("use program.{Package, PackageModule}")
out.append("")
out.append("\n\n".join(functions))
out.append("")
open(target, "w").write("\n".join(out))
