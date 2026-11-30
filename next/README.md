# next

The rebuild of Strata (SPEC.md, planned in REBUILD.md), beside the lab.

- `compiler/`: the new `strata` command. Until it builds itself it is a lab package, built by the lab's `strata`.
  - `tree`: the stored tree of SPEC.md section 3.
  - `token`: the lexer's tokens (section 1).
  - `written`: the tree as written, which `parse` gives and `elaborate` turns into the stored tree.
  - `lex`: the lexer of section 1 (`lex`, `render`, `line_column`), its laws and their tests.
  - `parse`: the parser of section 2 (`parse_module`, `parse_expression`), with `parse_cursor` (the place in the tokens, comments set aside), `parse_types`, `parse_patterns`, `parse_expressions` and `parse_statements`.
  - `sugar`: one builder per sugar form, giving its core form, and the readers that are their inverses.
  - `parse_tests`: the parser's tests.
  - `lab_backend`: a throwaway backend, a program of stored packages printed as one lab source text (`emit`); `lab_primitives` holds the lab code of each core primitive; `lab_backend_samples` are stored programs built by hand, for its tests.
  - `files`: a package folder read as modules' texts.
  - `main`: the `next` command: `next check DIR`, `next emit DIR -o OUT.st`, `next build DIR -o EXE`, `next run DIR -- ARGS`.
- `core/`: the package core in the new language. `interim.st` reaches the outside world until std's capabilities exist.
- `tools/run-examples.sh`: builds `next`, then builds and runs each program of `examples/run` and compares its output with its `expected.txt`.
- `examples/`: sample texts in the new language (`.st`), from SPEC.md's own examples, each a module that parses; `grammar.st` holds one of each form. The tests of `lex` and `parse_tests` read them.
