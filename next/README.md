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
- `core/`: the interim core library in the new language (section 12.1's modules): `Int`, `Real`, the machine integers and two floats with their operators and conversions, the refinements of 12.2, the collections and strings. A built-in the language can't express yet is declared `?primitive`.
- `elaborate_samples/`: programs `elaborate` accepts (`accepted/`) and programs it refuses (`refused/`, each with the problem it expects on its first line).
- `examples/`: sample texts in the new language (`.st`), from SPEC.md's own examples, each a module that parses; `grammar.st` holds one of each form. The tests of `lex` and `parse_tests` read them.
