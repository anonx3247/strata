# tree-sitter-strata

A tree-sitter grammar for Strata modules (`.strata` files). It follows SPEC.md sections 1 and 2, and the proof steps of section 8.4. Newlines are read as space; `src/scanner.c` handles the layout rules of SPEC.md 1.10 that tell one statement from the next: `f(x)` is a call and `f (x)` is not, and an index's `[`, a postfix `!` or `?` touch what they follow, and a binary `-` is on its line.

- Build and test: `npm install --no-save tree-sitter-cli`, then `npx tree-sitter generate && npx tree-sitter test`.
- Check against the sources: `npx tree-sitter parse --quiet $(find ../../compiler ../../core ../../std ../../examples -name '*.strata')` prints only files with errors.
- Queries: `highlights.scm` (Helix scopes, last match wins), `locals.scm`, `indents.scm`, `textobjects.scm`.
- Helix: see `../helix/languages.toml`.

`src/parser.c` is generated and committed, since editors build from `src/`. Every module of compiler, core, std and the examples parses without errors.
