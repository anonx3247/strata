# Trial 25 progress (branch lab-foreign-libraries)

Built on origin/main + origin/lab-pytorch (trial 18: `Result[T, ForeignError]` externs, `Release` counted handles).

- compiler/foreign (new module): `[foreign]` entries made into binding packages in `.strata/foreign/NAME`, stamped; C (clang JSON AST + `-dM -E` macros), Rust (rustdoc JSON with RUSTC_BOOTSTRAP=1, glue crate built by cargo), Python (a reader run by the package's Python, the shared `python` package embedding libpython).
- compiler/deps: `[foreign]` read (`foreign_entries`), each a path dependency on its binding; `foreign/` skipped as notes; `[python] executable`.
- compiler/main: `resolved_deps` makes bindings before resolving.
- examples/foreign/{sqlite,regex,python,bench}.
- Prototypes in target/proto (not committed).

## Where it stopped (2026-11-30): finished but TypeScript; see PR #765

Done and running:
- C: examples/foreign/sqlite runs (`SQLite 3.51.0 (3051000)`, `3 three 4.5`). Binding: 189 externs, 476 constants, 12 handles, a 189-method `Sqlite` capability (5,030 lines viewed), 96 functions left out (67 buffers/untyped pointers, 21 callbacks, 8 variadic). Notes: 23 lines (prepare_v2 with an I64 tail, step blocking, libversion_number `ensures`, Release for Sqlite3 and Sqlite3Stmt). std.sqlite by hand: 31 externs, 68 lines.
- Call cost (instructions, median of 3, 10M calls minus 0): direct extern c 142/iteration, binding capability method 258: +116 per call (the wrapper is a real Strata call with its frame). bench_c.txt.
- Binding generation: 18.5 G instructions and 460 MB against 4.0 G for a stamped `check` (std.json over clang's 6.7 MB dump).
- Rust: examples/foreign/regex runs (no JSON): Regex via glue (241 lines generated), Match as a getter record, Result -> ForeignError, Option<usize>, escape; 37 items left out (builders take self by value, iterators, generic Replacer). Every regex type is Send: nothing to refuse; `impl Local` emitted for !Send types but core has no `Local` yet.
- Python: examples/foreign/python runs end to end and releases every object (`Python objects held: 0`), with the prelude in .claude/handoffs/trial-25-sources/py/python_main3.st hand-copied into .strata/foreign/python. BUG left: floats reach Python as garbage (2.2e-314) through `foreign_python_floats(to_packed(self), n)` inside `impl ToPython for List[Float]`; the same call from main works (tested), so it is the impl/record path.

Next:
1. Put python_main3.st (PyObject as a record over PyHandle: codegen compiles no own methods or operator impls on an extern c type) and python.c with stdbool into foreign.st's embedded python_prelude/python_glue (regenerate with the lit() script in the transcript: each line a string literal), edit into compiler, rebuild one stage (through .claude/guard.sh).
2. Fix the floats bug; measure a Python call (np.add on 1-element arrays) against Python itself, and a regex `is_match` against a direct extern c.
3. Run tests/cases/build-a_c_header_is_read_into_a_binding; add Rust and Python cases (needs cargo / venv).
4. TypeScript (zod at ~/node_modules/zod): not started.
5. Merge origin/main, full bootstrap, PR body.
