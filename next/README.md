# next

The rebuild of Strata (SPEC.md, planned in REBUILD.md), beside the lab.

- `compiler/`: the new `strata` command. Until it builds itself it is a lab package, built by the lab's `strata`.
  - `tree`: the stored tree of SPEC.md section 3.
  - `token`: the lexer's tokens (section 1).
  - `written`: the tree as written, which `parse` gives and `elaborate` turns into the stored tree.
