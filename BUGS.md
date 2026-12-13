# Bugs to fix

Bugs in the current compiler, core, std and runtime; remove an entry in the PR that fixes it. Each was reproduced on main at 1d2b1963 (2026-12-12). The lab's bugs left with the lab (tag `last-lab`).

## Backend

- [ ] **a `spawn` in a comprehension whose call uses the comprehension's variable does not build.** `fn one(n: s64) -> s64 { n }` / `fn main() { scope { _ := [spawn one(n: task) for task in 0..4] } }` fails `strata build` with "internal: `main` was given 19 node indices and has 21 nodes". `spawn one(n: 1)` in the same comprehension builds, and so does `[spawn one(n: 0), spawn one(n: 1)]`.
  Where: compiler lowering (the node count of a `spawn` inside a comprehension's lambda that reads the lambda's parameter). Source: mutex-heap-measure PR (#1359). Confidence: sure (reproduced with the shared seed on origin/main, 2026-12-13).

- [ ] **changing a list two fields down copies the whole list.** With `type Table = { block: usize, stamps: []usize }` and `type Outer = { name: usize, table: Table, flat: []usize }`, `fn f(mut outer: Outer, at: usize) { mut outer.table.stamps.put(index: at, item: 1) }` copies `stamps` on each call: 400 thousand puts on a 20 thousand item list take 85 G instructions, against 77 M for `mut outer.flat.put(…)` one field down. Every `mut` method on a list or dict inside a record inside a record (or a `mut` parameter's record field's record) is quadratic.
  Where: compiler lowering of a nested `mut` place (the inner record is taken out, so the list is held twice when `put` checks `held_once`). Source: big-structures (count `Rewrite`). Confidence: sure (timed on main at f6c75116).

- [ ] **a slot whose address is taken keeps a holder until the function ends.** In `examples/run/pool_growth`'s inline body, `mut made.append(…)` takes the slot's address (`SlotAddress`), so the slot holds the list until the function returns. The list is then held twice, and its first growth copies instead of growing in place: 8 pool blocks, not the 7 a function body gives. This is not a leak.
  Where: the counting pass (backend.mir), slots whose address is taken. Confidence: sure.

- [ ] **`run --jit`: a panic's backtrace names no function of the program.** The runtime names frames with `dladdr`, which finds no symbol for code the JIT made, so a panic lists `in strata:backend.llvm.jit.run_jit` and the compiler's own frames after it instead of the program's (`checks_at_call`, `extern_ensures`, `extern_requires`, `loop_invariants`, `ref_cycle`, `ref_reentry`, `tasks_deadlock`, `tasks_panic`, `tasks_spawn_after_scope`). The exit code is right. Needs the JIT's symbols registered where the runtime looks (a perf map or GDB JIT interface read by the runtime, or names the backend writes beside each function).

- [ ] **`run --jit`: a static block is not in the program's image.** `in_program_image` (runtime/tasks.c) takes the executable's bounds (`_mh_execute_header` to `get_end`) as where static blocks lie; JIT code and constants lie elsewhere, so the share survey falls back to the block's depth to tell a static block from a heap one. No example has failed from it yet.

- [ ] **`.value` of a `Ptr` reads memory.** `vector := calloc(…)` (a `Ptr`), then `vector.value.to_int()` lowers as a load of the word at offset 8 of the address the `Ptr` holds, not as the word itself (seen in `backend.llvm.jit.run_jit`, worked around by taking the address as a `u64` result).

- [ ] **an array of arrays of a fixed length leaks.** `row: [4]s64 = filled_array(element: 1); g: [3][4]s64 = filled_array(element: row); console.print(f"{g[0][1]}")` ends with 2 blocks live (`STRATA_MEMORY=1`), with the shared seed and origin/main's core as with this branch.
  Where: compiler backend, counts of a `[n]T` whose elements are `[m]U` (an inline array inside a boxed one). Source: next-fixed-array-filled PR. Confidence: sure.
- [ ] **indexing a `[n]Bool` held in place gives LLVM text that does not compile.** `flags: [2]Bool = filled_array(element: true); console.print(f"{flags[0]}")` lowers `core:collections.at#…<core:numbers#1,core:types#9,2>` as taking an `i64` while passing the `[2 x i64]` aggregate (opt: "'%v' defined with type 'i64' but expected '[2 x i64]'"). `[2]s64`, `[2]f64`, `[3]u8` work (`inline_arrays`, `filled_arrays`).
  Where: compiler backend lowering of `Index` on an inline `[n]T` whose element is `Bool`. Source: next-fixed-array-filled PR. Confidence: sure (reproduced on main's build).
- [ ] **a list of bare `s128` and a lambda that captures an `s128` lower with `i64`.** `mut xs: []s128 = []; mut xs.push(v)` gives `call i64 @"core:collections.push…<class p>"(…, i64 %v)` with `%v` an `i128` (opt: "defined with type 'i128' but expected 'i64'"); `[Slot { coefficient: slot.coefficient * times } for slot in form.slots]` with `times: s128` loads the capture as `i64` and multiplies it as `i128`. A record holding the `s128` works in a list (rung 1 keeps its bounds as `Limit { most: s128 }` and scales forms with a loop until this is fixed).
  Where: compiler backend lowering of generic list routines (element class) and of lambda captures for `Signed[128]`. Source: next-rung-fast PR. Confidence: sure (reproduced in the build of the compiler).

- [ ] **a list of an inline record that the program releases but never builds does not link.** A program that holds `std.term.editor`'s `Editor` (whose `menu: Menu?` holds `items: []Completion`, `Completion` two `String`s) but never builds a `[]Completion` fails `strata build` at `opt`: "use of undefined value '@strata$words:std:term.editor#1'", from `strata$release<core:collections#1<std:term.editor#1>>`. Calling `with_menu(editor, items: [Completion { … }])` anywhere in the program makes it build.
  Where: compiler backend, `aggregate_parts` (backend/lower/module.strata): the release of a list of a counted aggregate names its words table, which is emitted only for aggregates noted elsewhere. Source: std-term PR. Confidence: sure (reproduced with the shared seed, 2026-12-12).
- [ ] **the least `s64` written as a constant overflows.** `let LOWEST: s64 = -9223372036854775807 - 1` and `console.print(f"{LOWEST}")` panics "an integer operation overflows its type": the constant is folded to -9223372036854775808 and lowered as `0 - (-9223372036854775808)`. `core.numbers` writes the same expression (line 1834). `core.memory`'s cell mark uses -2^62 instead.
  Where: compiler, constant folding or lowering of a negated literal. Source: atomic-type PR. Confidence: sure (reproduced with the shared seed).
- [ ] **a call of `Process.exit` does not build.** `use std.process.Process` / `fn finish(cap process: Process) -> Int { process.exit(0) }` / `fn main(cap process: Process) -> Int { finish(cap process) }` fails `strata build` with "backend: a mock's `exit`: its result type has no zero for a do-nothing method to give, in strata$dynamic<std:process#17>". The do-nothing mock method lowered for a capability's dynamic dispatch has no value to give for `Never`.
  Where: compiler backend lowering of a mock's do-nothing method whose result is `Never`. Source: small-wins stream (exit-teardown experiment). Confidence: sure (reproduced with the shared seed).
- [ ] **a `main` that returns `() ! String` often does not link.** `use std.io.Console` / `fn main(cap console: Console) -> () ! String { console.print("x") }` fails `strata build` at `opt`: "use of undefined value '@core:text.text#45'", called from `strata$entry` (the entry's handling of `main`'s `Err`). The same `main` returning `()` builds; some larger programs with `! String` build (they reach that core function some other way).
  Where: compiler backend, the entry's call of a core text function that the build does not emit. Source: fast-bytes stream. Confidence: sure (reproduced with the shared seed and with a stage built from origin/main, 2026-12-12).

- [ ] **pushing a range's variable onto a `[]u8` pushes nothing.** `mut bytes: []u8 = [1, 2, 255]; for at in 0..30 { mut bytes.push(at) }` leaves `bytes.len()` at 3 (also with `b: u8 = at; mut bytes.push(b)`); the same loop onto a `[]s64` gives 33, and `for at in 0..30 { mut bytes.push(7) }` gives 33. Reproduced on main c8aef1b7, before lists of `u8` were packed.
  Where: elaboration or lowering of a `for` over a range whose variable's type is inferred as `u8` (the loop seems to run no time). Source: packed-lists PR. Confidence: sure of the symptom, not of the place.

## Elaborate

- [ ] **a law over `(0..8).any(at -> …)` with shifts gets the wrong node count.** `law l(word: u64) holds f(word) == (0..8).any(at -> (word >> (at * 8)) & 255 == 10)` stops `build` with "internal: `l` was given 25 node indices and has 27 nodes". A helper function with a loop in its place works (`compiler/package/ranges.strata`, `has_byte_ten`).
  Where: compiler elaborate, node numbering of a lambda in a law's `holds`. Source: front-range PR. Confidence: sure.

## Printer

- [ ] **The printer drops the type of a static call on `usize`.** `strata fmt` on a package with `fn main(cap console: Console) { console.print(f"{usize.maximum()}") }` refuses to write it: the printed text gives "no `maximum` is in scope" (`examples/run/word_sizes` shows it). `usize.exact(x)` likewise becomes "no `exact` is in scope, and `Int` has no method `exact`".
  Where: compiler print (static calls on a machine integer type). Source: no-wrap-usize PR. Confidence: confirmed.
- [ ] **The printer drops the type of `usize.checked(...)`.** `fn f(x: Int) -> usize { match usize.checked(x) { Some(i) => i, None => 0 } }` reprints to text that gives "no `checked` is in scope, and `Int` has no method `checked`", then "`Some` is not a member of `Never`", so `strata fmt` refuses it. The compiler writes `usize(x)` (a Result) instead.
  Where: compiler print (static calls on a machine integer type). Source: no-wrap-usize PR. Confidence: confirmed.
- [ ] **The printer writes a distinct type's literal with an unresolvable path.** Reprinting `compiler/backend/mir/count.strata`, where `BlockIndex` was not imported, wrote `backend.mir.BlockIndex(1)`, which the checker can't resolve. The file's own import fixed it there. The printer should write a name the module can resolve, adding the import or writing the path through an existing one.
  Where: compiler print (expressions, sugar). Source: compiler-reorg PR #979. Confidence: confirmed.

## Core and verify

- [ ] **verify refutes `pages.poisoned` with a constant out of the s64 range.** `strata verify core pages` gives "pages.poisoned node 13, integer in range: refuted [z3] when pages.poisoned#3.parameter = 0, pages.poisoned#7.parameter = 0, core:pages#59#0.constant = 9223372036854775808". A constant of an `s64` can't be 2^63, and the loop is bounded by `at < total`, so the query lacks the constant's value or range. The check stays in the build.
  Where: compiler verification, encoding of a module `let` in a z3 query. Source: pages-refuted PR. Confidence: likely (counterexample out of type; reproduced on a0ef1cfb).
- [ ] **`pages.allocate_in` panics on overflow for a word count near the s64 maximum.** `total := size + HEADER_WORDS` is refuted with words = 9223372036854775806. It is a checked panic, not corruption. Callers (the backend's `strata_allocate_in`) give no bound, so a contract `words < MEMORY_BOUND` would need to be met by lowering.
  Where: core/pages.strata `allocate_in`. Source: pages-refuted PR. Confidence: sure.
- [ ] **`Ref.snapshot` and `Ref.mutate` can panic during the `Ref`'s own `mutate`.** verify refutes "panic unreachable" (memory.impl#72.snapshot node 33, mutate node 50) with a `Ref` whose state word is BUSY. This is the documented reentrancy panic: no contract can rule it out, so it stays a run-time panic until it becomes a Result or a static rule.
  Where: core/memory.strata `Ref`. Source: pages-refuted PR. Confidence: sure.
