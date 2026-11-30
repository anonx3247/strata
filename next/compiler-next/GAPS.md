# Open in the compiler's own tests

`next/tools/check.sh tests` runs `next test` on this package: 112 tests, the laws as tests among them (the lexer's laws over `next/examples`, the parser's shapes, elaborate's accepted and refused samples and the laws of section 3, the printer's round trips over core, std, the samples, the kernel, the prover and this package, the binary format's round trips over generated modules, core and the samples). These fail, each for a reason outside the test:

1. `parse_tests.statements` and `parse_tests.definitions` compare a `debug` text. The lab backend, which builds the tests, prints an atom with the lab name it gave it (`Tree__Arithmetic` for `Arithmetic`).
2. `print_round_trip`: the round trip of the new compiler's elaboration modules. The printed text of `declare` is refused: it names `world.ModelInfo` where a variable `world` is in scope.

What a build leaves out:

- A plain `next build` through the lab backend leaves out a test that reaches the outside world (the tests that read the samples); `next test` builds them.
- The LLVM backend does not build `next/examples/run/capabilities` yet (a call through a trait value); `check.sh` lists it as a gap.
- `next test` and `next dump` go through the lab backend and `next/core`; `next build --backend llvm` goes with `next/core-next`.

Left from the lab's modules when the `.st` files became the source: the laws' `decreases` clauses (a law has none in SPEC.md 2.3), and the lab proofs of the laws the lab's prover had proven (the laws are stated here, with their proof holes; `verify` is not built yet).
