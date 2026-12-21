# Bugs to fix

Bugs in the current compiler, core, std and runtime; remove an entry in the PR that fixes it. Each was reproduced on main at 1d2b1963 (2026-12-12). The lab's bugs left with the lab (tag `last-lab`).

## Backend

- [ ] **`x: s64 = -9223372036854775808` panics with an overflow.** The checker reads `-` and the literal together and accepts it (SPEC 3.4), but the program computes `Neg.neg` of 9223372036854775808 in `s64`, which overflows at run time. `-9223372036854775807` works.
  Where: compiler lowering of a negated integer literal (fold `-` of a literal into one constant of the expected type). Source: #1914. Confidence: sure (reproduced with main 169e66a99 and the #1914 branch, 2026-12-21).
- [ ] **a conversion of an `except` that returns reads garbage.** `length := usize(number(fail) except { return None })`, with `number` giving `Ok(8417)` as a `u64 ! String`, makes `length` 481036468504; bound first (`read := number(fail) except { return None }` then `usize(read)`) it is 8417. Seen in `package.tree_store.stored_package`, where it made every store entry fail to read back.
  Where: compiler lowering of `except` with a `return` handler inside a call's argument. Source: verify-startup branch. Confidence: sure (reproduced with a compiler of main at 169e66a99, 2026-12-21).
- [ ] **a `u64` read from a byte comes back with garbage in its high bits after `!`, when the function returns early.** With `fn take_number(mut reader: Reader) -> u64 ! Bool { byte := reader.bytes.get(reader.at) or { return Err(true) }; if byte < 128 { reader.at += 1; return u64(byte) }; Err(false) }`, the caller's `count := usize(take_number(mut reader)!)` gave 481036665112 for a byte 3. Writing `number := take_number(mut reader)!` then `usize(number)` gives 3, and so does the same function with no early `return` inside the `if`. Worked around in `backend.mir`'s `taken_words`.

- [ ] **a vector taken out of a tuple by a pattern is read as one word.** `(n, v) := pair` with `pair: (Int, Vector[s64, 4])` binds `v` from a load of the element's slot, as a word or a wide integer, not in the vector's own type; `pair.1` reads it whole (`load_element`).
  Where: compiler lowering of tuple patterns (`element_slots` users other than `load_element`). Source: vector-payloads PR (#1904). Confidence: likely (found reading the code, not run).

- [ ] **six range checks in `backend.mir.count` are refuted by `verify`.** `tools/refresh-proofs.sh compiler backend.mir.count` refutes these obligations. Each stays a check at run time, and none has failed in a build.
  - `impl#53.next_block` (`self.block += 1`, around line 1095), nodes 121 and 122, integer in range: refuted when the walker's `block` is 18446744073709551615 (`usize`'s maximum), so `+ 1` overflows.
  - `place_key` (`_place.block * 4294967296 + _place.index`), node 7, integer in range: refuted with `block = 4294967296, index = 0`, so the product overflows `usize`. Nodes 10 and 11: refuted with `block = 1, index = 18446744069414584320`, so the sum overflows. A place's block and index have no bound below 2^32.
  - `is_after` (`reached.item(place.block)`), node 13, index in range: refuted with `place = { block: 0, index: 21238 }`, `stop = { block: 2437, index: 8855 }` and `reached` empty. Nothing ties `reached`'s length to the place's block.

- [ ] **a comprehension over a range with a `u32` end gives an empty list.** `n: u32 = 5` then `items := [x for x in 0..n]` gives `items.len() == 0`. `for _ in 0..n { count += 1 }` counts 5, and with `m: u64 = 3`, `[x for x in 0..m]` has 3 items. Worked around in `backend.native` with `0..usize(n)`.
  Where: compiler lowering of comprehensions over ranges of narrow unsigned integers. Source: native-hello PR (#1687). Confidence: sure (reproduced with a compiler built from origin/main eefb8511b, 2026-12-16).

- [ ] **a comprehension that spawns inside `scope { }` stops lowering.** `sums: []s64 = scope { tasks: []Task[s64] = [(spawn total(ps: xs.copy())) for _ in 0..4]; [await t for t in tasks] }` gives "internal: `main` was given 103 node indices and has 107 nodes" (and the same for a function returning `[f(i) for i in 0..50]` inside such a program), while the same with `spawn` written out once per task builds.
  Where: lowering's node numbering of comprehensions inside a `scope` block. Source: list-items-in-place branch. Confidence: sure (reproduced with a compiler of main at 4427ef34f, 2026-12-17).

- [ ] **a shared body's calls have no landing pad.** `backend.mir.shared` makes one body for alike instances whose release routines differ; their cleanups (SPEC.md 9.2) name the first instance's releases, so `shared_body` clears them. A task stopping in a call from a shared body leaks what that frame holds (no crash). Fix: drop through the body's release-address parameters (`DropBy`) in the pad.
  Where: backend.mir.shared, backend.llvm.builder `landing_pad`. Confidence: sure (by construction).

- [ ] **a stack overflow unwinds nothing.** `task_fault` (runtime/tasks.c) resumes at `overflow_landing` with sp at the stack's top and fp = lr = 0, so the overflowed frames are cut off from the unwinder and their holders leak when the supervised task stops (SPEC.md 9.2 says so).
  Where: runtime/tasks.c `task_fault`. Confidence: sure.

- [ ] **records holding a `Routine` compare unequal when their fields are equal.** In `backend.mir.shared` (first version), `Shape = { hidden: Routine, uncounted: []usize, kept: []usize, slot_types: []ValueType }` was a `Dict` key. `hidden` was `Routine { ...routine, name: "", kept: Set {}, uncounted: Set {}, slot_types: Dict {}, … }`. For 292 pairs of `copied` instances, every field compared one by one with `==` (parameters, result, values, slots, blocks, both kind lists, result_kind, by_hand, lends, and the three lists; not `name`, `kept`, `uncounted` and `slot_types`, which were set to the same empty values) was `true`, but `a == b` on the whole `Shape` was `false`. Each instance stayed in a class of its own. A `Shape` whose fields are the routine's fields, with no `Routine`, `Set` or `Dict` inside, groups them correctly. A small program with a record holding an empty `Set` and an empty `Dict`, made by spreading a record that held full ones, compares equal, so there is no minimal repro yet. Suspects: derived `==` on `Routine` (14 fields, defaults, `Dict[SlotIndex, ValueType]` with a distinct key, `Set[ValueIndex]`), or values made in other tasks (`spread`).
  Where: derived equality, or hashing, of large records (compiler lowering of `==`), or of `Set`/`Dict` in core. Source: share-generic-bodies. Confidence: likely (seen with `dbg` in the compiler built from 938893b7+; not isolated).

- [ ] **a `spawn` in a comprehension whose call uses the comprehension's variable does not build.** `fn one(n: s64) -> s64 { n }` / `fn main() { scope { _ := [spawn one(n: task) for task in 0..4] } }` fails `strata build` with "internal: `main` was given 19 node indices and has 21 nodes". `spawn one(n: 1)` in the same comprehension builds, and so does `[spawn one(n: 0), spawn one(n: 1)]`.
  Where: compiler lowering (the node count of a `spawn` inside a comprehension's lambda that reads the lambda's parameter). Source: mutex-heap-measure PR (#1359). Confidence: sure (reproduced with the shared seed on origin/main, 2026-12-13).

- [ ] **a slot whose address is taken keeps a holder until the function ends.** In `examples/run/pool_growth`'s inline body, `mut made.append(…)` takes the slot's address (`SlotAddress`), so the slot holds the list until the function returns. The list is then held twice, and its first growth copies instead of growing in place: 8 pool blocks, not the 7 a function body gives. This is not a leak.
  Where: the counting pass (backend.mir), slots whose address is taken. Confidence: sure.

- [ ] **`run --jit`: a panic's backtrace names no function of the program.** The runtime names frames with `dladdr`, which finds no symbol for code the JIT made, so a panic lists `in strata:backend.llvm.jit.run_jit` and the compiler's own frames after it instead of the program's (`checks_at_call`, `extern_ensures`, `extern_requires`, `loop_invariants`, `ref_cycle`, `ref_reentry`, `tasks_deadlock`, `tasks_panic`, `tasks_spawn_after_scope`). The exit code is right. Needs the JIT's symbols registered where the runtime looks (a perf map or GDB JIT interface read by the runtime, or names the backend writes beside each function).

- [ ] **`run --jit`: a static block is not in the program's image.** `in_program_image` (runtime/tasks.c) takes the executable's bounds (`_mh_execute_header` to `get_end`) as where static blocks lie; JIT code and constants lie elsewhere, so the share survey falls back to the block's depth to tell a static block from a heap one. No example has failed from it yet.

- [ ] **`.value` of a `Ptr` reads memory.** `vector := calloc(…)` (a `Ptr`), then `vector.value.to_int()` lowers as a load of the word at offset 8 of the address the `Ptr` holds, not as the word itself (seen in `backend.llvm.jit.run_jit`, worked around by taking the address as a `u64` result).

- [ ] **a `mut` array parameter pushed into a `mut` list parameter leaks.** `fn stored_away(mut a: [..]usize, mut into: [][..]usize) -> usize requires a.len() == 4 { a[0] = 3; mut into.push(a); a[1] = 4; into[0][1] }`, called as `mut c: [..]usize = filled_list(count: 4, item: (0: usize)).to_array(); mut lists: [][..]usize = []; console.print(f"{stored_away(a: mut c, into: mut lists)}")`, ends with 3 blocks live (`STRATA_MEMORY=1`). The same push and write in `main`, with no call, leaves none.
  Where: compiler backend, counts of a `mut` array argument stored into another `mut` argument. Source: mut-unshared-2 PR. Confidence: sure (reproduced with the shared seed and origin/main 3089ef4f's core, 2026-12-14).

- [ ] **indexing a `[n]Bool` held in place gives LLVM text that does not compile.** `flags: [2]Bool = filled_array(element: true); console.print(f"{flags[0]}")` lowers `core:collections.at#…<core:numbers#1,core:types#9,2>` as taking an `i64` while passing the `[2 x i64]` aggregate (opt: "'%v' defined with type 'i64' but expected '[2 x i64]'"). `[2]s64`, `[2]f64`, `[3]u8` work (`inline_arrays`, `filled_arrays`).
  Where: compiler backend lowering of `Index` on an inline `[n]T` whose element is `Bool`. Source: next-fixed-array-filled PR. Confidence: sure (reproduced on main's build).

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

- [ ] **`STRATA_ALLOCATIONS` counts nothing.** It is meant to list the routines that allocate most, but a cold `build compiler` run with it prints only "allocated 0 MB in all; the routines that allocated most:". `runtime.c` sets `count_sites` when the variable is set,, and nothing reads it.
  Where: runtime (`count_sites`, `list_sites`) and the Strata allocator in core. Source: inline-records step B (#1387). Confidence: sure (on origin/main at 14041709, 2026-12-13).

- [ ] **a block under an allocator with no heap of its own that gives a tuple makes its blocks elsewhere.** With `examples/run/bump_block`'s `Bump`, `pair: (Bool, usize) = b { mut made: []s64 = [1, 2, 3]; mut made.push(4); (b.live() > 0, made.len()) }` gives `(false, 4)`, while the same body giving `b.live() > 0` alone gives `true`; afterwards `b.live()` is not 0, so `close`'s `requires` fails. The same with a `global` allocator.
  Where: compiler lowering of `Allocated` (`lowered_under`) for a result that is a block. Source: grada-globals. Confidence: sure (reproduced at 2026-12-16).

## Elaborate

- [ ] **the accepted sample `duties` is refused.** `elaborate_samples/accepted/duties.strata` line 83: "`checksum` keeps its parameter `_buffer` (it stores, sends, returns or moves it): write `move other` to give `other` away", so `the_accepted_samples_elaborate` and `the_round_trip_laws_hold_for_the_accepted_samples` (`strata test compiler accepted --integration`) fail.
  Where: the keeps-its-parameter check in elaborate, or the sample. Source: front-end profiling. Confidence: sure (main 4221d79a6, 2026-12-17).
- [ ] **the checker infers a type parameter from a field loop's own type.** In `flat.empty()`, `Tables[T, Kept] { f: no_rows() for f in Tables[T, Kept].fields }` was accepted: the value's expected type was the loop field's own type, and `no_rows[T]()` took `T` to be that field type, not the row type, with no error.
  Where: compiler/typecheck/records.strata, field comprehensions and `made_field_type`. Source: flat-core (#1758). Confidence: sure (seen while writing core/flat.strata, 2026-12-17).

- [ ] **globals: the checks SPEC.md 2.3 names are partly built.** Built: parse, print, `main` assigning any global, a `global mut`'s module assigning it, other assignments refused, a `global mut` named in a `spawn` body refused, reads and writes in a one-word cell, start values before `main`, a global allocator (`tensor.device { … }`). Not built: that `main` assigns each global with no start value before a call that may read it, and only once (an unset global reads as the word 0); a start value reading another global; a `global mut` reached by another module through `cap` (section 6.9) or by a function a task calls (section 10.4), and its rules in arenas and freezing (10.4, 10.11); globals wider than a word (refused at build); start values under `strata test` (its entry runs none); the MIR model (`backend.mir.model`) stops at a global's cell.
  Where: typecheck (`global_assignment`, `mutable_in_task`), backend.lower (`global_starts`, `lower_entry`). Source: grada-globals. Confidence: sure.


- [ ] **A frozen value reached through a field, or made by `region { … }`, stored in a value made before its region is accepted.** #1539 refuses the store only when the stored value is a variable bound to the region's value or a direct `region.freeze(x)` call (`region_value_stored_outside`, `region_of_value`). A field of a region's value (`mut outside.push(held.rows)`) or a value built in `region { … }` stored into an outer receiver while the region is open is not traced. SPEC.md 10.4 says `check` refuses it.
  Where: compiler elaborate (`region_of_value` in infer.strata). Confidence: likely (from reading the code, not reproduced).

- [ ] **`xs.sorted()` is accepted when the element type has no `Ord`.** `distinct type Index = usize` / `fn earlier(items: []Index) -> []Index { items.sorted() }` checks ("ok"), then `build` fails in the backend: "no impl of `Ord` gives `lt` for the type …, in strata$less<…>". `first < second` on two `Index` is refused correctly ("no impl of `Ord` takes `Index` and `Index`"); the gap is `List.sorted`, which has no bound on `T` (its doc: "bounds are not built yet") and which lowering turns into `sorted_by` with `<`. By SPEC §6.6 a distinct type has no `Ord`, so the checker should refuse the call. Needs bounds on a method of a generic type (`fn sorted(self) -> []T where T: Ord`), or the checker requiring `Ord` on `T` at a `sorted` call. Seen in #1488 (`mir` `kept: Set[ValueIndex]` sorted).
  Where: compiler elaborate (method bounds), core/collections.strata `List.sorted`. Confidence: sure (reproduced with the shared seed, 2026-12-14).


## Printer

- [ ] **the printer can't reprint a record pattern on a made member.** `strata fmt` on examples/run/made_member_after_record_arm refuses `Number { value } => value` ("the pattern leaves fields out", "no `value` is in scope"): `Number` is a member `Shown[s64]` makes.
  Where: the printer's world (`print/world.strata`), which does not resolve made members in patterns. Source: flat-speed (#1899). Confidence: sure (2026-12-21).
- [ ] **the printer drops the type arguments of a generic call whose arguments don't name them.** `match of_columns[Chain, Never](columns) { Ok(tree) => …, Err(_) => … }` (in a module that declares `Chain`) is refused by `strata fmt`: "the printer's text of this package does not check … write the type here: it could not be inferred". `of_columns`'s `T` and `Kept` appear only in its result. The workaround is an annotated binding: `read: Result[Flat[Chain, Never], ColumnsRefused] = of_columns(columns)`.
  Where: the printer, which reprints a call from the elaborated tree without its explicit type arguments. Source: flat-speed (#1899). Confidence: sure (2026-12-21).
- [ ] **`strata fmt` moves a `//` comment that stands between two definitions.** With a package whose `main.strata` is

  ```strata
  /// One.
  pub type One = { pub a: s64, pub b: s64 }

  // A section

  /// Two.
  pub type Two = { pub a: s64, pub b: s64 }

  fn main() {}
  ```

  the first `strata fmt FOLDER` puts `// A section` under `/// Two.`, and the second puts it inside the type, after `pub a: s64,`, with the record broken over lines. So `fmt FOLDER --check` refuses what `fmt` just wrote.
  Where: the parser's attachment of comments, or the printer's place for them (not isolated). Source: type-list-design branch. Confidence: sure (reproduced with a compiler built from origin/main acb039d77, 2026-12-17).

- [ ] **`strata fmt` drops a `ValueIndex(...)` conversion.** `strata fmt compiler` reprints `compiler/backend/mir/count.strata`, in `without_passed_along` (around line 3243), and changes what the code means. Before: `|| source_slots(code, block, at: index, value: ValueIndex(first_of(code, at))).len() > 0)`. After: `|| source_slots(code, block, at: index, value: first_of(code, at)).len() > 0)`. The file was in canonical form on main, so `fmt --check` does not report it.
  Where: the printer (`strata fmt`), a conversion call written as an argument inside a condition that spans several lines. Source: z3-keep PR (#1847). Confidence: sure (seen with the compiler built from that branch, 2026-12-17).

- [ ] **`fmt` flips a binding's type back and forth.** In `compiler/verification/obligation/walk.strata` (`lane_at`, `mask_at`), `value := match … { … }`, whose arms give `smt_terms.TermId` in some places and `Int` in others, reprints as `value: Int = match …`; that reprints back as `value := match …`, so `fmt --check` never passes. Writing `value: smt_terms.TermId = match …` is stable (done in #1505). Seen once the printer changes of #1464 (a `KnownType` counted as unnamed) met #1495's code.
  Where: the printer's choice of when to write a binding's type (compiler printer, known types of `match` with arms of an alias and its base). Confidence: sure (reproduced with #1505's stage 1, 2026-12-14).

- [ ] **The printer drops the type of a static call on `usize`.** `strata fmt` on a package with `fn main(cap console: Console) { console.print(f"{usize.maximum()}") }` refuses to write it: the printed text gives "no `maximum` is in scope" (`examples/run/word_sizes` shows it). `usize.exact(x)` likewise becomes "no `exact` is in scope, and `Int` has no method `exact`".
  Where: compiler print (static calls on a machine integer type). Source: no-wrap-usize PR. Confidence: confirmed.
- [ ] **The printer drops the type of `usize.checked(...)`.** `fn f(x: Int) -> usize { match usize.checked(x) { Some(i) => i, None => 0 } }` reprints to text that gives "no `checked` is in scope, and `Int` has no method `checked`", then "`Some` is not a member of `Never`", so `strata fmt` refuses it. The compiler writes `usize(x)` (a Result) instead.
  Where: compiler print (static calls on a machine integer type). Source: no-wrap-usize PR. Confidence: confirmed.
- [ ] **The printer writes a distinct type's literal with an unresolvable path.** Reprinting `compiler/backend/mir/count.strata`, where `BlockIndex` was not imported, wrote `backend.mir.BlockIndex(1)`, which the checker can't resolve. The file's own import fixed it there. The printer should write a name the module can resolve, adding the import or writing the path through an existing one.
  Where: compiler print (expressions, sugar). Source: compiler-reorg PR #979. Confidence: confirmed.
- [ ] **`fmt` refuses four examples: the printed text does not check.** `strata fmt` on each says "the printer's text of this package does not check" and writes nothing. The shared seed gives the same problems:
  - `examples/run/floats` 40:84 and 40:108: "no conversion gives a `f64` from a `_`".
  - `examples/run/reals` 27:79 "no conversion gives a `Real` from a `_`", 28:20 and 28:31 "no conversion gives a `Int` from a `_`".
  - `examples/run/static_methods` 59:12, 60:14: "no `found` is in scope" (`u8.found(wanted: true)` printed without its type, like the `usize` entries above).
  - `examples/run/several_words` 66:5 "`Some[Wrapped]` is not a record", 66:45 "no `c` is in scope" (the pattern `Some(Wrapped { c, .. })`).
  Where: compiler print (conversions written without their type, static calls, record patterns inside a variant). Source: decimal-positional PR #1704. Confidence: sure (reproduced with the shared seed, 2026-12-16).

## Core and verify

- [ ] **`checked_add` and `checked_mul` of `u128` fail an `ensures`; `checked_add`, `checked_sub` and `checked_mul` of `s128` give `None`.** `fn f(a, b: u128) -> u128? { a.checked_mul(b) }` with `a: 18446744073709551616, b: 18446744073709551615` panics "an `ensures` is false"; `(3: s128).checked_mul(-7)` prints `None`. The same with LLVM and with the native backend.
  Where: `Self.checked` of `core/numbers.strata` for wide integers. Source: native-self branch. Confidence: sure (2026-12-16).
- [ ] **verify cannot prove an `ensures` on a `mut` list or set after a call, so it runs at run time.** `bytes.write_unsigned` (`ensures out == old out + unsigned_bytes(value)`, or the weaker `out.len() == old out.len() + unsigned_size(value)`) and `backend.mir.count.set_held` (`ensures held.contains(slot) == now`) come back unknown: "not encoded: it rests on a `mut` argument after a call" (push, insert and remove are known by their contracts alone). Left unproven, the check runs on each call, and `old out` keeps a copy of the buffer, so every push copied it (a build ran for minutes). Both contracts were dropped in #1686. Put them back once verify proves them.
  Where: verification encoder (`mut` arguments after a call; `Set` and `List` models for push/insert/remove). Source: compiler-allocations (#1686). Confidence: sure.

- [ ] **a let-bound name in a loop's range stops the kernel's inner loop lemma.** In `verification.static.rung.nothing_known`, `count := _names.len()` with `for row in 0..count` and `for column in 0..count` (and `count` in the invariants) leaves `nothing_known_has_cell` unproven: the inner loop's lemma is not used. Writing `_names.len()` in each place proves it (9 s); `nothing_known` is written that way until this is fixed.
  Where: compiler verification, kernel loop lemmas (let-bound names in loop ranges and invariants). Source: rung1-read-once PR. Confidence: sure (bisected: removing only the binding proves `only_has_cells`).

- [ ] **the kernel times out on `loops.halving_eight`.** `strata verify examples/laws` gives `loops.halving_eight: unknown (timed out): the kernel was stopped after 30 s`, on main as built by the seed (2026-12-14), so `tools/check.sh kernel` fails. `halving_nine` on the same function is proven. Where: the kernel's evaluation of a `while` with a `break` (`repeat_of`). Confidence: sure.

- [ ] **the kernel refuses a call that changes a `mut` argument inside a larger expression, and a function that calls itself and changes a parameter.** `y := 1 + f(mut x)` and `while g(mut x) { … }` are refused ("a call that changes an argument inside an expression"); a recursive function with a `mut` parameter is refused. A call in a statement's place, bound by `v := f(mut x)`, or in a function's last place is read (#1478). Where: compiler/verification/kernel/translate.strata (`changing_call`, `function_made`). Confidence: sure.

- [ ] **a record that holds a list of itself has no datatype z3 accepts.** For `type Tree = { label: String, kids: []Tree }`, z3 refuses the declared datatype as "not well-founded": the list's sort is a sequence of `Tree`, and z3 takes no datatype through a sequence. Laws over such a record are unknown.
  Where: compiler verification.smt.logic_sorts (the datatype declarations; a list of the type itself needs a datatype list of its own in the logic). Source: encoder-gaps-2. Confidence: sure (z3's message, 2026-12-14).

- [ ] **`strata verify` can't select a method by name.** `strata verify core collections.Dict.remove`, `collections.remove`, `collections.swap_remove` and `collections.List.swap_remove` all match nothing (0 of each verdict, exit 0). Only top-level functions and laws are selected, so a changed method can be verified only by verifying its whole module.
  Where: verify's selector matching (compiler/command/verify). Source: dict-in-place. Confidence: sure.

- [ ] **a parked task holds 40 to 53 KB.** `runtime/tests/run.sh`'s `many` parks 100000 tasks on a channel under a 3000 MB cap, and is killed at 3555 MB. `MEASURE=1 STRATA_CARRIERS=4 TASKS=N test-plain many` (the test linked against each commit's own core, runtime and compiler seed) gives the same sizes before the tasks.c port and after it, so this is not a regression of #1414-#1430 or #1439:
  - d6c152b96 (before #1414): 52.8 KB each at N=10000, 40.1 KB each at N=20000.
  - f1680d6d3 (main, after #1439): 51.2 KB at 10000, 45.3 KB at 20000.
  Before #1409 the tests did not link either (11 symbols undefined). A task's heap holds two or three pages (16384 to 24576 words) for three or four live blocks (`PAGE_WORDS_HELD` in `task_value_message`).
  Where: core.pages (how many pages a new heap claims) or the task's stack. Confidence: sure about the sizes (measured 2026-12-14), not about the cause.

- [ ] **kernel proofs of the compiler's syntax laws take over 30 s each.** `strata verify compiler` stops 31 laws at the kernel's 30 s limit (`kernel_seconds`) and keeps them as "unknown (timed out)": `storage.codec_run.tree_round_trip`, the twelve `syntax.sugar.*_reads_back` laws and eighteen `syntax.walk` laws (`through_identity`, `through_all_identity`, `through_optional_identity`, `map_statement_identity`, `map_pattern_identity`, `map_expression_identity`, `map_definition_identity`, `map_identity`, `through_kept`, `map_kept_agrees`, `map_append`, `optional_kept`, `definition_children_kept`, `expression_children_kept`, `pattern_children_kept`, `statement_children_kept`, `children_map_kept`, `map_children_maps`). Alone, `through_optional_identity` took 115 s and `compound_assignment_reads_back` over 30 s; a sample shows the time in `kernel.core.infer`, `instantiate` and `equal`, checking the large `syntax.written` and `syntax.tree` types each law reads. With no limit, the first law that reads them pays most of it and the laws after it reuse the translator: on 0.7.0, `propagate_error_reads_back` and `tree_round_trip` took about 86 s each and the other sugar laws under a second.
  Where: compiler/verification/kernel (translation of large recursive types and their recursors). Source: verify-cache PR. Confidence: sure (each times out alone; `--retry-unknown` asks them again).
- [ ] **verify refutes `pages.poisoned` with a constant out of the s64 range.** `strata verify core pages` gives "pages.poisoned node 13, integer in range: refuted [z3] when pages.poisoned#3.parameter = 0, pages.poisoned#7.parameter = 0, core:pages#59#0.constant = 9223372036854775808". A constant of an `s64` can't be 2^63, and the loop is bounded by `at < total`, so the query lacks the constant's value or range. The check stays in the build.
  Where: compiler verification, encoding of a module `let` in a z3 query. Source: pages-refuted PR. Confidence: likely (counterexample out of type; reproduced on a0ef1cfb).
- [ ] **`pages.allocate_in` panics on overflow for a word count near the s64 maximum.** `total := size + HEADER_WORDS` is refuted with words = 9223372036854775806. It is a checked panic, not corruption. Callers (the backend's `strata_allocate_in`) give no bound, so a contract `words < MEMORY_BOUND` would need to be met by lowering.
  Where: core/pages.strata `allocate_in`. Source: pages-refuted PR. Confidence: sure.
- [ ] **`Ref.snapshot` and `Ref.mutate` can panic during the `Ref`'s own `mutate`.** verify refutes "panic unreachable" (memory.impl#72.snapshot node 33, mutate node 50) with a `Ref` whose state word is BUSY. This is the documented reentrancy panic: no contract can rule it out, so it stays a run-time panic until it becomes a Result or a static rule.
  Where: core/memory.strata `Ref`. Source: pages-refuted PR. Confidence: sure.

- [ ] **a record literal that breaks a field refinement is accepted inside a law or proof.** `strata check` accepts `Sized { size: 0 }` (with `size: Int where it != 0`) in a law's statement or proof step; in a function body it is an obligation. The kernel's refinement oracle (#1647) is taken for goal variables only, so such a literal can't reach it (laws-refused `built_zero_contradiction`), but the literal itself should be an obligation or refused.
  Where: compiler checker for law bodies and proof steps. Confidence: sure (reproduced with a scratch package).

- [ ] **The round-trip laws of number literals are not proven.** `numbers_round_trip` (a `?proof` hole) and `decimals_round_trip` (stated, `verify` gives unknown) in `compiler/print/tokens.strata`: the prover can't show that the lexer's `read_number` (`literal_value`, `decimal_value`) inverts `digits_text`/`decimal_digits` (division of byte naturals); it knows `read_number`, `byte_at`, `digits_text` and `decimal_digits` by their contracts alone.
  Where: compiler verification (lemmas on `natural_of_digits` and `divide`, strings as byte sequences). Source: decimal-positional PR #1704. Confidence: sure (verify on #1704, 2026-12-16).
- [ ] **`for_all` and `exists` are not built.** SPEC.md 12 states them for contracts and laws; `where for_all((x: T) -> …)` gives "no `for_all` is in scope". So `Where[T]`'s invariant `view.evaluate(x) == predicate(x)` (SPEC.md 6.7) can't be written on the type.
  Where: core and the verifier's quantifiers. Source: where-view PR. Confidence: sure (seed of 2026-12-16).

- [ ] **obligations inside a lambda's body are not checked by `verify`.** `(y) -> (y >= limit: Bool where it == view.eval(y))`, false at `y == limit`, gives no obligation at all, so a `where`'s view can't be checked at the site that makes it either.
  Where: verification, lambda bodies. Source: where-view PR. Confidence: sure (seed of 2026-12-16).

## Runtime

- [ ] **a task's record is 8-byte aligned, and `Task` asks for 16.** `strata_task_spawn` takes the record from `record_taken(TASK_RECORD_BYTES)` (core.pages' `strata_record_taken`, 8-byte aligned) and accesses it as a `Task`, which requires 16-byte alignment. Under the address sanitizer's undefined-behaviour checks, 17 of the C tests fail with "member access within misaligned address … for type 'Task'" at `runtime/tasks.c` `strata_task_spawn` (`runtime/tests/run.sh asan`: blocking_order, carriers, many, memory_regions, own_thread, ping_pong, pipeline, race, select, spawn_await, spawn_cost, stress, supervised, value_compacted, value_handed, virtual_clock, waiting_outside). Plain, tsan and seeded runs pass.
  Where: runtime/tasks.c `strata_task_spawn`, core.pages `strata_record_taken`. Confidence: sure (reproduced on main at 05cdf40f, 2026-12-15).

## Examples

- [ ] **two programs of `examples/measure` no longer check.** `atomic_handles` spawns `held(handle: plain, …)` with a plain `[]Int`, and `mutex_heaps` spawns `updated(cells, …)` with a plain `[]Mutex[[]usize]`. Since plain counted values never cross tasks implicitly (SPEC.md 9.6, 2026-12-14), `check` refuses both ("a task can't capture `plain`" / "`cells`"). The refusal is right; the programs are stale: `cells` should be an `Arc` (`arc { … }`), and `atomic_handles`' "plain4" case has no valid form (a plain block from four tasks is what 9.6 forbids), so it goes or becomes an `arc` case. `tools/check.sh` builds no program of `examples/measure`, so nothing caught it.
  Where: examples/measure/atomic_handles, examples/measure/mutex_heaps; tools/check.sh (no `check` of examples/measure). Confidence: sure (refused by the shared seed at 7e7368dfe).

- `tools/check.sh` "sample laws through verify": `returned_atoms.key_one_is_a_word` comes out unknown when the whole folder is verified (430 proven, 10 refuted, 6 unknown on main), but is proven when verified alone. Something in verifying the folder together (context or budget sharing) loses it.

- [ ] **verify: a law that unfolds one `let` runs out of budget; `get(...) or {}` on a missing key is not encoded.** `counted_keeping(kept: {}) == counted_from(complete_kinds(kept: {}), …)` (only a `let` unfolded) hits the 2M budget; "an absent key gives the empty set from `get(k) or {}`" is "not encoded". Blocks `reused_facts_count_alike` and `prepared_keeps_nothing` (compiler/backend/mir/count.strata, #1711). Where: verification encoder (let unfolding, Dict get with default). Source: #1711. Confidence: sure (2026-12-16).
