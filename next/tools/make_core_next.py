#!/usr/bin/env python3
"""Writes next/core-next/numbers.st, types.st, ops.st, iter.st and resource.st
from next/core's: the same declarations, and an `Eq` for each integer type. The integer operations
stay `?primitive`: the backend lowers each to a call of the C runtime
(compiler-next/lower_numbers.st)."""
import os
import shutil

here = os.path.dirname(os.path.abspath(__file__))
core = os.path.join(here, "..", "core")
target = os.path.join(here, "..", "core-next")

integers = ["Int"] + [f"{sign}{bits}" for bits in (8, 16, 32, 64) for sign in ("s", "u")]

text = open(os.path.join(core, "numbers.st")).read()
text = text.replace(
    "//! Interim: each operation is a `?primitive`, which the backend gives.",
    "//! Each integer operation is a `?primitive` the backend lowers to a call of the C runtime, which panics when a result is outside its type. The floats and `Real` have no code yet.",
)
for kind in integers:
    text += f"""
impl Eq for {kind} {{
  fn eq(self, other: {kind}) -> Bool {{
    ?primitive
  }}
}}
"""
os.makedirs(target, exist_ok=True)
open(os.path.join(target, "numbers.st"), "w").write(text)
for name in ("types.st", "ops.st", "iter.st", "resource.st"):
    shutil.copy(os.path.join(core, name), os.path.join(target, name))
