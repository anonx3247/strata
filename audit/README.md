# Spec audit (2026-12-04)

What is built in `next/` compared with SPEC.md, subsection by subsection. Each report gives a status per subsection, the code's evidence, and each difference with its kind and severity.

| Report | Sections | Breaks correctness | Design deviation | Missing feature | Nit |
|---|---|---|---|---|---|
| [s0-4.md](s0-4.md) | 0–4: lexer, syntax, printer, tree, cache | 1 | 9 | 13 | 28 |
| [s5-7.md](s5-7.md) | 5–7: names, types, semantics | 4 | 14 | 29 | 20 |
| [s8-11.md](s8-11.md) | 8 verification, 11 foreign code | 8 | 10 | 21 | 18 |
| [s9-14.md](s9-14.md) | 9, 10, 12–14: tasks, memory, core, std, commands | 5 | 17 | 12 | 32 |

A fix removes its line below and marks the finding fixed in its report, with the PR.

## Correctness bugs and who fixes them

Verification gives a false verdict:
- 8.1 A refinement at a typed binding is proven from itself (`s: Small = 50`). Prover.
- 8.1 Totality is not tracked across calls; a false law is proven from a function that never returns. Prover.
- 8.7 A kept kernel verdict outlives the code it is about. Kernel.
- 11.1 `verify` runs a non-`pure` extern reached through a function value. Prover.
- 11.1 An extern's unproven `requires` isn't checked at run time; a non-`pure` extern's `ensures` is never checked after the call, while callers take it as a fact. Prover.

Memory:
- 10.3 A failed file operation in an arena, in a loop, is used after it is freed (`last_error` in the arena's heap). Task runtime.
- 10.3 Arena memory is never given back when a block crosses the arena's edge. Task runtime.
- 10.4 A frozen value escapes through a call or an assignment. Task runtime.
- 11.1 A `String` argument of an `extern c` is passed as one word, not pointer and length; no other type is converted. Numbers and layout.

Rules not enforced:
- 5.3 Any package reaches `core.runtime` by its path. Elaborate.
- 5.5 A private field is read through a record pattern from another module. Elaborate.
- 6.9 Program code makes a capability. Elaborate.
- 3.4 A structural field id is FNV-1a, not SHA-256, and two names with one id aren't refused. Store.

Values:
- 12.6, 7.2 Equal dicts and sets give their entries in different orders. Spec laws (structural order).

## Questions for the user

- 10.3: release inside an arena. Either blocks are counted and released as anywhere else (built: no barrier, no list), or releases are skipped inside an arena and everything is freed at its end (the barrier and the list are then needed). The spec needs the sentence either way.
- 6.10: a ghost mock changes its block through a non-`mut` receiver (`Console.print` takes `self`). PR #926 waits on this.

## Spec fixes owed

- 0: the overview's first example doesn't check (`String.lines`, `fold`'s named arguments).
- 1.x: law `lex_render` is false as written (`0x1.5` renders as `1 .5`).
- 2.5 against 7.1: the order of a chained comparison's operands.
- 10.3: a `return` from two arenas deep is built; the spec says it isn't.
- `integration test` (#872) is built and the spec doesn't mention it.
- 8.1: a sentence on laws proven from a function that never returns.

A later code audit, of bugs and soundness rather than spec coverage: [code-2026-12-08/](code-2026-12-08/README.md).
