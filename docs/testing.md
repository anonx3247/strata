# Testing

Strata is tested in three ways:

- **Proofs.** Contracts, refinements and laws, proven by `strata verify`. Verify what you changed by name, module then definition: `strata verify std fs.last_failure`, or a whole module: `strata verify std fs`.
- **`test` blocks**, run by `strata test FOLDER`, for what can't be proven yet or touches the outside world. The compiler's own tests include the laws of SPEC.md run as tests (lexer, parser, elaborate and printer round trips); those expected to fail are listed in `compiler/known-failures.txt`.
- **Examples.** Each program of `examples/run` is a package with an `expected.txt`: it is built, run, and its output compared.

## tools/check.sh

What to run before a pull request. It builds the compiler if needed (`tools/bootstrap.sh`; `BUILD=1` builds it again), then runs each step, printing its time; the output is in `target/logs`. A step's name runs that step alone:

- `check`: `strata fmt --check` on core, std and compiler, then `check` of the compiler.
- `packages`: the sample packages with `[dependencies]`.
- `examples`: each `examples/run` program built and run against `expected.txt` (and `exit-code.txt`); run again with freed blocks poisoned and with blocks counted, so a leak or a use after free fails; an example with a `proven-calls.txt` is verified first.
- `invariants`, `fuzz`: `fix --invariants` and fuzzing on copies of their examples, against expected output.
- `verdicts`: `verify` on each package of `examples/verify`, its verdicts against the expected ones.
- `kernel`: `tools/kernel-check.sh`, the kernel's goals; the laws of `examples/laws` proven, none of `examples/laws-refused`.
- `tests`: `strata test` on the compiler and the examples with an `expected-tests.txt`; the example `seeded` under six seeds, each twice.
- `integration`: `strata test --integration`, with real capabilities.
- `storage`: text as the source: concurrent edits, canonical form, merges through `merge-file`.
- `reproducible`: one example built twice from different folders gives the same bytes.
- `release`: `build --release` and `--certify`.

```sh
tools/check.sh examples      # one step
```

Run the steps for what you changed, not the whole suite. A new behaviour gets an example in `examples/run` only when it touches the outside world; otherwise a law or a contract.
