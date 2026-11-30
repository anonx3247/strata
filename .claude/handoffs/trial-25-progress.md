# Trial 25 progress (branch lab-foreign-libraries)

Built on origin/main + origin/lab-pytorch (trial 18: `Result[T, ForeignError]` externs, `Release` counted handles).

- compiler/foreign (new module): `[foreign]` entries made into binding packages in `.strata/foreign/NAME`, stamped; C (clang JSON AST + `-dM -E` macros), Rust (rustdoc JSON with RUSTC_BOOTSTRAP=1, glue crate built by cargo), Python (a reader run by the package's Python, the shared `python` package embedding libpython).
- compiler/deps: `[foreign]` read (`foreign_entries`), each a path dependency on its binding; `foreign/` skipped as notes; `[python] executable`.
- compiler/main: `resolved_deps` makes bindings before resolving.
- examples/foreign/{sqlite,regex,python,bench}.
- Prototypes in target/proto (not committed).
