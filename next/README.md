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
  - `elaborate`: names and types, from the written tree to the stored tree (sections 5 and 6): `elaborate_package(written, dependencies)`, and `elaborate_with_core`. Its parts:
    - `walk`: the stored tree's nodes, `children` and `map_children` (section 3.1); `number`: node indices through them.
    - `world`: the types elaboration computes with and what each key names; `read`: stored modules read into it; `builtin_keys`: core's keys, looked up by name once.
    - `types`: unification with the occurs check, subtyping, the stored expression of a type; `patterns`: exhaustiveness, in one place.
    - `state`: a module's names (section 5.3), the tables it fills, node making; `infer`: expressions, statements, patterns and types; `declare`: definitions, interfaces first and bodies after; `settle`: types and deferred targets put into the tree.
    - `laws`: the laws of section 3 as checks of a stored package; `dump`: a stored definition as lines; `elaborate_tests`: the tests.
  - `lab_backend`: a throwaway backend, a program of stored packages printed as one lab source text (`emit`); `lab_primitives` holds the lab code of each core primitive; `lab_backend_samples` are stored programs built by hand, for its tests.
  - `files`: a package folder read as modules' texts.
  - `main`: the `next` command: `next check DIR`, `next emit DIR -o OUT.st`, `next build DIR -o EXE`, `next run DIR -- ARGS`.
- `kernel/`: rung 3 of the verification ladder (SPEC.md section 8.5), written in the new language; its own package until it joins the compiler. `next0 run next/kernel` proves its goals and prints `expected.txt`.
  - `kernel_core`: the trusted part. Terms, `infer`, `check`, `weak_head`, `convertible`, inductive types with recursors, the built-in equality, integers and integer axioms, and `define`, `declare`, `add_inductives`, `prove`.
  - Untrusted, checked by it: `names` (terms written with names, the library's name table), `library` (connectives, equality's lemmas, natural numbers, lists), `rewrite` (normal forms and rewriting), `steps` (the proof steps of section 8.4 and `proven`), `linear_arithmetic` (the `arithmetic` procedure), `integers` (its lemmas), `main` (the tests).
  - `GAPS.md`: what the new compiler refused or got wrong on the way.
- `core/`: the interim core library in the new language (section 12.1's modules). A built-in the language can't express yet is declared `?primitive`. `interim.st` reaches the outside world until std's capabilities exist.
- `tools/run-examples.sh`: builds `next`, then builds and runs each program of `examples/run` and compares its output with its `expected.txt`.
- `elaborate_samples/`: programs `elaborate` accepts (`accepted/`) and programs it refuses (`refused/`, each with the problem it expects on its first line).
- `examples/`: sample texts in the new language (`.st`), from SPEC.md's own examples, each a module that parses; `grammar.st` holds one of each form. The tests of `lex` and `parse_tests` read them.
