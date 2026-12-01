# Open in the compiler's own tests

`next/tools/check.sh tests` runs `next test` on this package: 117 tests, the laws as tests among them (the lexer's laws over `next/examples`, the parser's shapes, elaborate's accepted and refused samples and the laws of section 3, the printer's round trips over core, std, the samples, the kernel, the prover and this package, the binary format's round trips over generated modules, core and the samples). These fail:

1. `print_round_trip`: the round trip of the new compiler's elaboration modules. The printed text of `declare` is refused: it names `world.ModelInfo` where a variable `world` is in scope.

Left from the lab's modules when the `.st` files became the source: the laws' `decreases` clauses (a law has none in SPEC.md 2.3), and the lab proofs of the laws the lab's prover had proven (the laws are stated here, with their proof holes; `verify` is not built yet).

Mocks (SPEC.md 6.10) as the LLVM backend builds them: a test's `cap` parameters and `mock T` are do-nothing values; a do-nothing method gives `()`, `None`, `Ok(())`, the `Err` of a record of zeros, `false`, 0, `""` or a record of zeros. Not built: `with Ghost`, `with Generated`, the zero of a collection or a tuple, and the concrete capabilities the runtime is to give tests (`Files` with a temporary folder): a test's `Files` is a mock too.

# Open after module files and the first commands

`next/tools/check.sh store` stores copies of `core`, `std` and this package as module files and builds the compiler from the files alone: the same LLVM text as the build from text. `next check --full` on those copies reads every stored module again from its printed text (SPEC.md 2.11, `stored_round_trip`); it holds for every module but these, each the printer's or elaborate's to settle:

1. `declare`, `verify`: the printed text names a type through its module (`world.ModelInfo`, `smt_terms.TermError`) where a variable of the module's name is in scope ("no type `ModelInfo` is in that module").
2. `core`'s `collections` (four places) and `interim` (one): "write the type here: it could not be inferred", for a binding whose written type the printer left out (`key := value_of(runtime_load(…))`).
3. `std`'s `fs`, `io`, `process`: the text elaborates, to another tree than the one stored.

Until they are, an `edit` of a module that one of these uses is refused when it reads them again (they are checked with it), and `check --full` reports them.

What the commands do not do yet:

- One `edit` at a time per package: there is no lock (SPEC.md 14.3). The journal (`.strata/edit.journal`) is there: a write that stops is finished or undone by the next command.
- `edit` with nothing piped in (the editor), the pager and the pickers (L5); `rename`, `move`, `new`.
- `view`'s `--core` is `--as-core`: `--core FOLDER` is the driver's interim way to find core.
- `--json` is on `check`, `view`, `edit` and `store`; not on `build`, `run`, `test`.
- A new name's id follows from its module and its place (`renumber.drawn`), so a module read from text and the same module stored have the same ids, and `--seed` changes them. SPEC.md 3.1 says "at random".
- The LLVM backend does not lower `old` in an `ensures`: `bytes.write_all` states none.

# Open after the merge driver

- A definition changed on both sides is one `Conflict` of the two whole definitions. SPEC.md 4.9's node-by-node merge, with a `Hole` at the smallest subtree changed differently, is not built.
- The parser does not read a conflict back (`<<<<<<<` markers, `?conflict { … }`): a module that holds one is edited from its ours side, and the edit must give each conflicted definition. Text with one side chosen is how that is done by hand.
- An id drawn again on their side is rewritten in the module merged only: another module of their branch that refers to it keeps the old id, which is then ours' definition. `check` after the merge shows it when the types differ, not when they agree.
- Inside a conflict, an id both sides declare (a parameter both renamed) has ours' name on both sides.
- `view-file` reads core and std at each call (`--core`, `NEXT_CORE`, else `next/core` from where git runs it).
- `merge-file` does not check the merge with its package: the stamps do at the next `check`.
