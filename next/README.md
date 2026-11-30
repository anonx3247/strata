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
- `examples/`: sample texts in the new language (`.st`), from SPEC.md's own examples, each a module that parses; `grammar.st` holds one of each form. The tests of `lex` and `parse_tests` read them.
