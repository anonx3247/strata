#!/usr/bin/env python3
"""Writes next/backend-trial/walk.st, a copy of compiler-next/walk.st in which
`[node] + list` is written `one(node) + list`: elaborate does not take a list
literal of one member added to a list of its sum yet (compiler-next/GAPS.md,
2). When it does, the trial links the module itself."""
import os
import re

here = os.path.dirname(os.path.abspath(__file__))
text = open(os.path.join(here, "..", "compiler-next", "walk.st")).read()
text = re.sub(r"\[((?:Expression|Pattern|Definition)Node\((?:[^()\[\]]|\([^()]*\))*\))\]", r"one(\1)", text)
text += """
/// A list of one node. In this trial's copy of the module it stands where the port's module writes `[node]` before a `+`.
fn one(_node: Node) -> List[Node] {
  [_node]
}
"""
open(os.path.join(here, "..", "backend-trial", "walk.st"), "w").write(text)
