# Open in the compiler's own tests

`next/tools/check.sh tests` runs `next test` on this package: 128 tests, the laws as tests among them (the lexer's laws over `next/examples`, the parser's shapes, elaborate's accepted and refused samples and the laws of section 3, the printer's round trips over core, std, the samples, the kernel, the prover and this package, the binary format's round trips over generated modules, core and the samples). All pass.

Left from the lab's modules when the lab's text became the source: the laws' `decreases` clauses (a law has none in SPEC.md 2.3), and the lab proofs of the laws the lab's prover had proven (the laws are stated here, with their proof holes; `verify` is not built yet).

Mocks (SPEC.md 6.10) as the LLVM backend builds them: a test's `cap` parameters and `mock T` are do-nothing values; a do-nothing method gives `()`, `None`, `Ok(())`, the `Err` of a record of zeros, `false`, 0, `""` or a record of zeros. Not built: the concrete capabilities the runtime is to give tests (`Files` with a temporary folder): a test's `Files` is a mock too.

# Open after text became the source

Module files are canonical text (SPEC.md 2.10); trees are kept in memory only (section 4). What is not built, or built another way than the spec says:

- `[n]T` (SPEC.md 2.4): core has no `Array`, so the parser and the printer don't have the form.
- The lexer does not read git's conflict markers as tokens (4.9): a file that holds them does not parse. `Conflict` definitions and conflict holes still exist in the tree and the printer; nothing makes one any more.
- `strata rename` (3.1) is not built: a rename by hand is a removal and an addition, and its ids are drawn again.
- Ids are drawn from the package, the module and the place of a name (`renumber.drawn`), not at random, when a module is read: two commands reading one text give the same ids. `edit --seed` still changes the ids of the names it adds; nothing keeps an id between runs.
- The language server's save is not built. `fmt` reprints; `fmt --check` (in the pre-commit hook and check.sh) refuses.
- The samples under `elaborate_samples`, `examples` and `kernel-check` are `.strata` text never checked for canonical form (the refused samples are wrong on purpose).
- The printer's settings for the short type forms are still fields of `Settings` (the tests of the long forms use them); no command sets them.
- `view --types` with the short forms is not read back by any test.
- `merge-file` merges whole definitions by name and leaves the rest to `git merge-file`; it does not check the merge.
- One `edit` at a time per package (the lock); a command that only reads takes no lock.
- `edit` with nothing piped in (the editor), the pager and the pickers (L5); `move`, `new`.
- `view`'s `--core` is `--as-core`: `--core FOLDER` is the driver's interim way to find core.
- `--json` is on `check`, `view`, `edit`; not on `build`, `run`.

# L3: open after tasks

Tasks (SPEC.md 9, 10.3 to 10.5) run through `next/runtime/tasks.c` and the lowering of `scope`, `spawn`, `await`, `select`, `race`, `arena` and `frozen`. What is not built, or built another way than the spec's words:

- **Linux**: the C tests pass in a container (`tools/tasks-linux.sh`): on arm64 plain, under both sanitizers and under seeds; on x86-64, emulated, plain and under seeds (the sanitizers' runtimes do not start under the emulation). The compiler, built on Linux arm64 from the LLVM text the bootstrap gives on macOS, checks itself and builds and runs every example (`tools/linux-check.sh`). Not done on Linux: a bootstrap (the compiler building itself there), the other parts of `check.sh`, x86-64 for the compiler and the examples, and a release.
- **Captures shared by the scope** (10.5): a value a `spawn` captures from outside its scope (bound before the scope began, in the routine the `spawn` is written in; every capture of a `race`'s arm), whose type holds no channel's end, no function, no trait value and no `Owned`, is shared by the scope, uncopied. Any other capture is copied: a value bound inside the scope, and every capture of a `spawn` written in a lambda's body, whose scope is another routine's. Marking a value shared walks its blocks once for a scope.
- **Arenas** (10.3): sealed. The checker refuses what the body can't do (step 2). Lowering leaves no count operation in the body's blocks and allocates its blocks never counted (`IMMORTAL`), freed in one step at the end. Each input, and every block reached from it, is counted nowhere while the arena runs: its count is saved at the start (a generated walk per type, `strata$input_walk`, with core.memory's `arena_input_block` on each block; it stops at a block already never counted) and put back at the end (`arena_inputs_restore`), before the value is copied out deep, a block reached twice copied once. The inputs are held until the arena's end. A static text is told from an arena's block by its address lying in the program's image. The walk takes a closure's block but not what it captured.
  Left of the sealed-arena steps:
  4. updates in place: a block made in an arena is never held once, so a change of one copies it (a list built by `push` in a loop is copied each round); the bit per block of SPEC 10.3, or held-once proven statically, is not built;
  6. done: std.http runs each handler in an arena (the request and the router its inputs), the router frozen for the connections;
  7. the laws `arena_sealed` and `arena_counts_nothing` (core.memory) are stated over `run_model`, not proven or fuzzed.
  The size clause, `arena (a) size mebibytes(8) { … }` (a `Bytes`, core.task): the arena takes one chunk of that size, and an allocation past it panics. The check is never left out: `verify` proving the body allocates at most its size is not built.
- **Frozen** (10.4): `frozen (a, b, …) { body }` freezes each name into a region of its own, not one region for all, so a block reached from two names is copied twice.
- **`Owned`** (10.7, to try): `send(move x)` of an `Owned` whose value is one block with memory of its own (64 words or more, holding no other value) moves the block with no copy; anything else is copied. The counting pass does not know `move`.
- **Helper threads** run `extern c blocking fn` calls, a file's read and write, a program run by `Process.run` and `read_line`. std's `net` waits on sockets through `strata_descriptor_wait` (kqueue) and calls `getaddrinfo` and `connect` as `extern c blocking fn`s. It is IPv4 only; a failed `connect` or `accept` gives no reason, since `errno` is not readable from Strata (`__error` is a name Strata refuses).
- **Resources** other than a channel's ends are not closed when a task is stopped (std has none that stay open yet).
- **Under a seed** an `OwnThread` task runs on the one carrier. `next test` sets no seed: `STRATA_SEED` does.
- **A stall's place** (`--stalls`) is the routine running when the stall ended (with the task's spawn site), not the calls when it was first seen: that needs the ticker to sample another thread's stack. **A copy's type** (`--copies`) is named for a generated copy routine; a block of plain words and a task's captures are shown as such, not by type.
- **A frozen value that leaves its block** (10.4): the checker refuses the name as the block's value, returned, kept by a task that outlives the block, and assigned to a variable bound outside; what it can't see by the words (a part given back by a function the frozen value was passed to) is copied out at the block's end, the region's blocks with it, as the lab does. The result is always copied whole, whether it holds a frozen block or not.
- **A task's record** is freed by its scope's task or by its carrier, whichever lets go last; its stack by its own carrier.
- **`for` over an iterator**: a receiver is lowered, any other `Iterator` is not. `await` takes a task, a list of tasks, and a tuple of those.
- **A spawning lambda kept by a callee** (9.1, an open problem): a lambda that spawns into the scope around it, given to a call whose callee stores or returns it, is not refused. A later call of it after the scope ended is a run-time panic in `strata_task_spawn` (the scope must be one the running task has open); example `tasks_spawn_after_scope`. A future version refuses it at compile time.
- The laws of 9.16 and 10.8 are stated in core (`task`, `channel`, `memory`, over `run_model`), not proven: tested by `runtime/tests/run.sh` and `tools/tasks-check.sh`.
- The thread sanitizer's own runtime never returns on `tasks_placed` (a thread 200000 calls deep); with 2000 it passes.
- The check at every function entry and loop back edge costs the compiler 3 to 7% of its own time.

# L2

What REBUILD.md's L2 names for typing (SPEC.md 6.6 to 6.11, 12), tried on main on 2026-12-04 with one small program each. A line says what happens now. The order is the order to build in, most used first.

## Traits (6.6, 6.7)

Built, and refused where the spec refuses: a trait value of a tagged type (a record, a sum's member) passed, stored and called (#895); a type's own method and a trait's method of one name, refused where the second impl is declared; one impl for a trait and a type; the orphan rule, blanket impls included; two traits giving one method name (`Trait.m(x)` says which, and runs); variance, inferred and checked; an open record as a parameter's type, and a record refused as a bound; a trait's `ghost` state, its own `ensures` and its laws, with each impl's `ghost name = e`; a trait refused as a type when a method gives a `Self` or has type parameters; methods through a bound; a `distinct` type without its base's impls.

Open:

2. **A trait value of a type without a tag** (a number, a text, a `Bool`, a tuple): a variable of such a type passes the check; a literal does not (`shown(thing: 4)`: "`Named` is expected, found `_`"), and no impl can be written for a tuple.
4. **A parameter with a default that an impl adds** runs on the type; through a bound the backend refuses the program (`through#…<…>` is not well formed).
7. **`Ord`** has no default for `gt` and `ge` (12.3 writes them from `lt` and `le`), and `Low < High` on two atoms of one sum finds no impl: the operands keep their members' types.
8. **`derive`** of `Eq`, `Hash`, `Debug` and `Display` is refused: they are built in for every type (SPEC.md 6.6). A derive of another trait (`derive Ord`, `derive Add for distinct type`) is reported as not built; derives with exceptions are not built.
9. **A law's proof in an impl** (`law name by …`) is reported as not built.
10. (built) The underscore rule (5.6): a leading `_` is refused on a field, a variable, a function, a constant, a law, a test, a module and a package.
11. **An impl over a type parameter bound by a named sum, in core** (`impl[T: FixedWidth] Add for T`, with `type FixedWidth = s8 | … | usize` in numbers.strata) is not read into core's world: `read_definition` fails with "a type that names a local which is no type parameter" for each such impl. The same bound written inline (`T: s8 | u8 | …`) reads, and so does a named sum bound in a user package. Elaborate reports every read failure of both passes. Likely cause, found with `where` on value parameters: in core, a type parameter's binder was counted while elaborating its bounds, and elaboration there counts nodes the stored tree does not hold, so the binder index named no `TypeParameter` node; value parameters now take their index from the stored subtrees' sizes.
12. **Value parameters** (6.7): an integer value parameter (`type Padded[width: u8 where it <= 16]`) is declared, applied (`Padded[4]`), compared (`Padded[4]` is not `Padded[8]`) and passed through a generic function. A value argument is checked against the parameter's type and its refinement where that computes from literals, `it`, comparisons and arithmetic (`Padded[20]` is refused); `_` stands for every value (`Signed[_]`, stored as `AnyValue`, matched by any value argument) and is refused for a type parameter. `where` on an impl's value parameters is built: stored as the bounds of its last value parameter, it selects the impl (`ConditionBound`, computed once the values are known) and two impls whose `where`s cannot both hold over the values 0 to 255 of at most two free parameters don't overlap; a value parameter is a value in expressions (`Int(n)`). Not yet: defaults, optional value parameters, atom and tuple value parameters, arithmetic in types (`[n + m]T`). `where` on a generic function's value parameters is written in its brackets (`fn f[m: u8, n: u8 where m <= n]`) and checked at each call once the values are known.
13. **Machine integers** (7.3): `Signed[n]` and `Unsigned[n]` with `sN`/`uN` as spelling, operators, `Eq`, `Ord` and own methods written once. Not yet: widths above 64, tied to the own-size layout stream: MIR's `ValueType` is `Word | Bit | Nothing`, and calls, slots, record fields (one word each), list items and generic code all carry one word per value; `s65` … `s128` need a MIR value type wider than a word (LLVM `i<n>`, stored in 16 bytes aligned to 16) that flows through parameters, results, slots, fields and the instantiations of generic code, with the text and hash of such values written in core, after own-size fields land (no boxing, SPEC.md 7.3). `usize` is `distinct type usize = Unsigned[64]`; its impls are one-line `?primitive`s the backend lowers as `Unsigned[64]`'s, and the backend reads `usize` as a word, not a wrapper. The conversions are one family over `Signed[m]`, `Unsigned[n]`, `usize`, `Int`, the floats and `Real`, guarded by `where`; `Integer`, `MachineInteger` and `Display` are written once; the kernel reads `Signed[n]`/`Unsigned[n]` with their ranges.

## Capabilities and mocks (6.9, 6.10)

Built: `Capability`; a named record refused a capability field; a structural record of capabilities as one `cap` parameter, each field counted on its own; a lambda refused a captured capability and given a `cap` parameter; `cap` and `mut` marks asked for and checked; a capability passed and never used; a capability that changes state of its own lent to one task at a time; `mock T` in a test and for a test's `cap` parameters; a mock outside a test, and a mock of a method without a zero, refused.

Open:

11. (built) A do-nothing method gives an empty `List`, `Set` or `Dict`, and a tuple of its elements' zeros.
12. (removed from the language: `mock T with Ghost` and `with Generated`, IDEAS.md "Richer mocks".)
13. **A test's concrete capabilities** (`Files` with a temporary folder, `Clock`, `Random`): each is a do-nothing mock.
14. (built) `view` shows a pure function as `pure fn NAME` at level 0, `pure` before its `fn` at level 1, and `"pure": true` with `--json`; the text at level 2 (what `edit` reads) leaves it out.
15. (built) `assumed` is refused outside capability code (an impl of a capability trait for a concrete type) and externs.
16. From tasks (L3, listed so they are not lost): a lent capability given back at `await` and not only at the scope's end; a use after `close` of a captured sender in the same task.

## Values (6.11, 12)

Built: `mut` belonging to the variable, the marks, overlapping `mut` arguments refused; `Dict` and `Set` with their literals, `dict` and `set`, every method of 12.6, and `for` over each; lambdas with captures taken when made, returned, stored in a record's field, passed where a function type is expected, with a block as a body; a capture refused an assignment; list comprehensions over lists, nested and with several `for`; `Display` and `Debug` of records, sums, tuples, `Option`, `distinct` types and a type's own impl; `for` over a type's own `Iterator` or `Iterable`.

Open:

17. (built) `Display` of a `List`, a `Dict` or a `Set` is its `Debug`: the literal, its items shown by their `Debug` (`["a"]`, `Dict { "a": 3 }`). The spec says nothing of a collection's `Display`.
18. (built) A comprehension goes over a `Set`, a `Dict`, a `Range` and a `RangeInclusive` too: core's `Gathered[T]: Iterable[T]` gives them `map`, `filter` and `flat_map`, written once over `for item in self`. A type of a program gets them with `impl Gathered[T] for …`. Each gives a list at once: nothing is lazy.
19. (answered by the spec) `for c in text` over a `String` is refused: SPEC.md 12.5 reads a text through its parts, and the message names `s.bytes()`, `s.code_points()` and `s.graphemes()`.
20. **`dbg`** checks and is left out of every build; `run --debug` is no flag.
21. **`len` on a trait of finite collections**, `FiniteIterator` as that trait and `Iterator` both, and `xs.iter()` giving one (the user's decision of 2026-12-03): `len` is each collection's own method.
22. **Adapters of an iterator** (`map`, `filter`, `take`, `drop`, `enumerate`, `zip`, `flat_map`) are written in `core.iter` and do not run: their records hold a trait value (item 1).
23. Floats are L4: `x: f64 = 1.5` checks and the backend has no `Display` for it.

## A question for the spec

A lambda's parameter with a leading `_` (5.6 allows the underscore "only on a function's or method's parameter"). The compiler's own code, an example and a sample write `(_text: String) -> …` so that the lambda is called without the name; forbidding it turns every call of a lambda bound to a name into a call by name. It is accepted for now.

## Open after conflict markers are read

- A conflict around whole definitions reads as ours: the tree holds no `Conflict` definition for it (SPEC.md 4.9). `check` lists it with both sides, from the text.
- Markers are read where a statement or a definition goes. Elsewhere (between parameters, fields or match arms, or inside an expression that spans lines) they are a parse error at the marker.
- A name a conflicted side binds is not in scope after the conflict: each side is a block of its own.
- The printer writes the labels `ours`, `base` and `theirs`, whatever git wrote; a module holding markers is never reprinted, so its file keeps git's labels until an edit.

## Open after `rename` and the pre-commit hook

- `rename` renames a definition (`module.name`), a variant (`module.Type.Variant`), a field (`module.Type.field`, `module.Type.Variant.field`), a method (`module.Type.method`) and a parameter (`module.function.parameter`). A local, a type parameter and a module are not renamed by it. It prints again every module that refers to the renamed one, which is slow for a module many use (the printer, 0.8 ms a line).
- Closed, not reproduced: changing `proof_cache.load`/`save` in place was reported to leave `ProofCache` as `?` in the interfaces of `ladder` and `verify`. With the two functions named `load` and `save` again, the package reads from text with no cache and checks, with this build and with the shared seed. The report predates the fix that stopped a module out of canonical form being elaborated a second time (#904), which gave the same kind of unknown key.
- The pre-commit hook checks the files of the working tree, not the staged ones, and checks each whole package a staged module file is in. A hook someone else wrote is left as it is.
- `setup-git` still sets `merge-file` as the merge driver every time; SPEC.md 14.3 makes that a choice.
- Found on the way: the printer writes `shapes.area(4)` as `area(4)` when `area` is imported too, which leaves `use shapes` unused; `check` then says ok from the cache while `run` reports the unused import.

# Spec laws stated over holes

Every law SPEC.md names is stated in the code under its name (`grep -rw 'law NAME' next/`). These are stated over functions that are not written yet: each such function's body is a hole, and `next holes next/compiler-next` lists them. A law here can be neither proven nor run until its holes are filled.

- `round_trip.sugar_choice` (2.11): `chosen_sugar`, `reads_as_node`. The printer chooses a sugar inside each form's printing; no function gives the text chosen for one node or reads one node's text back.
- `laws.binder_in_scope` (3.1), `laws.one_meaning` (5.3): `in_scope`, `in_scope_named`. `elaborate` keeps its scopes on the written tree, in its state.
- `laws.every_binder_named` (3.2): `binds_without_id`, `made_by_sugar`. A stored binder a sugar introduced is known only by having no name.
- `laws.stored_is_typed` (3.8): `well_typed`. A stored definition is checked today by printing it and elaborating the text again.
- `laws.printed_names_resolve` (5.9): `resolve`, `printed_name`.
- `laws.one_impl`, `laws.one_target`, `laws.matches_exhaustive`, `laws.sum_members_disjoint`, `laws.hash_read_is_current` (6.12): `impls_for`, `targets`, `covers`, `disjoint`, `is_error`, `hash_read`, `current_code_hash`, `depends_on`.
- `certificate_replays` (8.11) and `proofs_outside_hashes` (4.4) are stated in `verification/certificate.strata`, over holes (`released_executable`, `replayed_verdicts`, `without_proofs`); not proven. `check-certificate FOLDER NAME.certificate` (8.8) builds again (with `--check-invariants` when the certificate records it), compares and replays each package's proofs on that package and the ones before it (check.sh part `release`). It takes the source folder as an argument.
- `command_laws.rename_keeps_proofs` (8.11): `verdict_in`, by a definition's key; the proof cache names a definition by its name today.
- `command_laws.presentation_only`, `command_laws.picker_given_up` (14.7): colour, paging and pickers are not built.
- `run_laws` (6.12, 7.8, 8.11, 10.8, 11.4): `values_have_their_types`, `narrowing_holds`, `pure_is_deterministic`, `values_never_change`, `floats_stay_finite`, `in_place`, `proven_holds`, `memory_invisible`, `released_once`, `send_respected`, and the prover's soundness, `proven_is_true` and `proven_if_it_ends_is_true`. They are about runs, and the model of evaluation (`Run`, `value_at`, `run_on`, `condition_holds`, ...) is holes.
- `foreign_laws` (11.2, 11.4): `c_bindings_agree`, `handles_are_capabilities`, `cstrings_hold_no_nul`, `versions_agree`. std's SQLite is not built. A C handle (`distinct type H = Ptr`) is a capability (`elaborate.world.is_handle_shape`): passed with `cap`, never in a named record's field or a list; bind-c writes `cap` on handle parameters.
- **`extern c` (SPEC.md 11.1), what is left**: built are machine integers and floats at their C widths, `Bool`, handles (`distinct type H = Ptr`), `Option[H]`, `String` and `[..]T` of numbers as a pointer, their length a parameter of their own tied by a `requires`, `mut [..]T` written by C in place, `CString` arguments and results, `Option[CString]` results, records as C structs (by value, by pointer as `mut`, as results), `mut` numbers, handles, `Option` of a handle and records, text by pointer and length in a c_bindings module (`mut x: String`, a `String` result), `Result[T, ForeignError]` (`NotFinite`, `NullString`, `NotUtf8`), and two externs of one symbol with different C types (a routine each). Not built: arrays of records, the C++ wrapper (`Thrown`). Function pointers don't cross (SPEC.md 11.1).
- **C headers (SPEC.md 11.2), what is left**: `next bind-c HEADER` writes a header's binding (externs, handle types for opaque structs, `enum` and `#define` constants, first-paragraph docs), read through `clang -E -C` and `clang -dM -E` by a small C declaration reader in Strata (`foreign.c_header`). `bind-c HEADER --package FOLDER` writes the binding as a package (`foreign = "c"` in its strata.toml) whose capability contract, named after the library, has the library's functions as methods; the runtime gives `main` its one implementation, and a test a do-nothing mock. `[foreign]` in `strata.toml` (`name = { c = "header.h", link = "lib" }`) makes the binding package in `.strata/foreign/NAME`, stamped by the header's name and text and the compiler, and loads it as a dependency; `link` is passed to the linker as `-l` (by `build`/`run` only, not `test`). A header the package doesn't hold is found by clang (`#include <h>`), and its stamp doesn't see its text change. A C function whose name isn't a Strata function's name (`zlibVersion`, a keyword) is bound in snake_case with its symbol written: `extern c "zlibVersion" fn zlib_version()`. c_bindings modules (`c_bindings/NAME.strata`, or `--c-bindings FILE`) replace or add externs, and their `pure` externs are plain functions of the binding, fuzzed by `verify`; a `(pointer, length)` pair is read as a `String` through them; C structs are read as records. A pointer to a number or a `const char *` followed by a length parameter (`n`, or a name ending in `len`, `length`, `count`, `size`) is read as an array or a `String` with a `requires` tying them; a name the rule misses leaves a `Ptr` or `CString`, and a parameter it wrongly takes for a length (`strncmp`'s `n`) gets a `requires` stronger than C's. Not built: function pointers as parameters (named in the binding's list of what it left out), static linking with dead stripping.
- In core, over `run_model`'s primitives (`?primitive`, never filled: they are the model): `memory.weak_never_keeps` (`Weak` is built late) and the size half of `memory.freezing_keeps_values`.

## Open after the kept annotation

- The printer keeps `(e: T)` around a call of a function with a type parameter that only its result names, where the printer knows of no expected type. The printer does not follow the expected type everywhere inference does (an operand of an operator, an assigned value, a receiver), so such a call there is written with its type even when inference would have had it.
- A binding written with a type that inference would give anyway still loses it (`pattern: Int? = if …` becomes `pattern := if …`); the tree is the same.
- Other forms whose type only an annotation settles (a literal of a type that is not the default, an empty list) are not covered by this rule: none was seen to lose its meaning, and none is tested.
- The contracts of `print_expressions.operand` and the law `looser_operand_is_parenthesized` are not proven: `verify` gives `unknown: not encoded` for them (a `mut` argument after a call, forms the encoder does not read: `value`, `matches`; a parameter with refined parts), here and before this change. The premise added for the kept annotation is checked only when the tests run.

# L4: layout, to build

- **Own-size fields, what is left** (records built: machine integers below 64 bits packed by `pack_slots`, `run/packed_fields`). Not built: list elements at their own size (core's buffers are words: wait for `Array`), refined `Int`s in the smallest width, floats narrower than f64 (held as doubles in a word), `Bool` as a bit, tuples. A field wider than 64 bits takes whole words in `pack_slots`, but loads, stores and calls still move one word.

- **A general niche rule in `wrapper_of`** (`lower.strata`). A sum's member that wraps a value is held as the value itself whenever the payload's type has a word it can never be, and that word stands for the other member: an odd word, a pointer, a value out of a refinement's range. Built: an integer whose values fit 32 bits, in the member's word beside the tag (a machine integer of at most 32 bits, or one whose refinement's interval fits, `run/refined_niches`; only conjuncts comparing `it` with literals are read, `syntax.bounds`); `Some` of a text or of a named record or tuple (`List` among them) held as the pointer itself; a record held inline (item 3) must leave this rule (`run/pointer_niches`). Such a `Some` is boxed, for that payload type across the whole program, when a sum of the program holds it beside any member other than an atom (`pointer_member`, `boxed`: lowering runs again). Not built: `Some` of a closure, other members than `Some` (`Ok` of a pointer), and a contract value of an `Option` type (its tag is read from its block). Exceptions: payloads that use every bit pattern (`s64`, `u64`, `Int` with no bounding refinement), and nested options, which need two different `None`s.
- **A refined integer held in the smallest width its range needs.** `Int where 0 <= it < 10` as a `u8`, or as 4 bits in a `Packed` record or an array. `a + b` on refined values gives an `Int`. Where a refined result is expected, the operation is refused unless the bound is proven: nothing is refined back for free. Narrow arithmetic applies only where the result's range is known from proven bounds (an interval for each expression); anywhere else it is ordinary `Int` arithmetic. The type's out-of-range values give an option over it a niche for free.
- A `distinct` type that wraps a narrow integer is still a block: its word is reached as a field's place (`field_place`) in the reads, writes and `mut` paths.

# L6: compile time, what is left

- **Constants** (SPEC.md 6.7, 7.7) are evaluated while compiling by `stored.evaluate`, a walk of the stored tree over integers (`Int` and the machine integers, their primitives checked against their types), `Bool`, text (`+`, `==`, the order), atoms, members, records, tuples and lists (`len`, `is_empty`, `get`, `push`), blocks, `if`, `match`, `while`, `for` over lists and ranges, assignments to variables and their fields, and calls of functions with bodies and of contracts' methods by the receiver's impl. Lowering builds the literal it gives in place of the expression. What it has no rule for yet (floats, `Real`, `Dict`, `Set`, f-strings, lambdas, `mut` arguments other than `push`, parameters left to their defaults, generic code whose values carry type parameters) is computed when the program runs, as before; a constant that needs a capability or a foreign function, panics, or runs past 50,000,000 steps or 2,000 calls deep is refused by `check` (and `build`), where its value is written.
- A constant's value is still a routine called at each use, now building the literal.
- **Types as values** (SPEC.md 6.7): a type name or a type parameter written as a value is a `Type`; on a `Type` value `name`, `parameters`, `kind` and `fields` read core's `TypeView` (`RecordKind`, `SumKind`, `BuiltinKind`; `Field` is `{ name, type_, public }`, its `default` waiting for core's `Expression`). The evaluator reads them, so a constant may compute over types, calling functions with `Type` parameters. Not built: a type applied to arguments as a value (`List[Int]`), reads of a sum's member as a type, `t.key`.
- **Compiled once per value** (SPEC.md 6.7): a function with a parameter of a type that exists only while compiling (`Type`, `TypeView`, `Kind`, `Field`, or one holding them) called from run-time code is an instance per list of argument values (`$known<n>`), the arguments evaluated where the call is written. In it, an expression that reads those values is folded to its literal; an `if` or `match` on them keeps the branch taken; a `for` over them is unrolled (`For.unrolled`, set by `check` when the items are of such a type), `break` and `continue` included; an immutable variable of such a type is known while compiling. `check` refuses one in a field of a program's type or in a variable that changes. Not built: such a parameter still takes a word (0) at run time; method calls and function values with such parameters (the argument is lowered and lowering reports it); a sum's payload of such a type is not refused by `check`; a value that cannot be folded is reported by lowering, not `check`; `Key` and `Impl` (not in core yet).
- **Type functions** (SPEC.md 6.7): core's `Record { fields }` and `Sum { members }`; the kind bound `T: Record` (core's `Record`, held as the bound `{ .. }`; a program's own type named `Record` shadows it); a type definition whose value is an expression is a type function. Applying one (`Patch[User]`) evaluates it while compiling: the checker through the world's index (the dependencies, and the package once its type functions and the functions they call are elaborated: a package that defines a type function has its interfaces and bodies elaborated once more), each made shape kept in the world's `made` by the function's key and the arguments' keys; lowering through `stored/made.strata`, which computes every application written with known arguments into the index's `made`. A made field's id is derived from its name. A type applied as a value (`List[Int]`, `Change[f.type_]`) is a `Type`; the evaluator runs lambdas and core's list `map`, `filter`, `flat_map`, `any`, `all`. Not built: a type function that makes a `Sum` or a `Type` when applied; an application whose arguments are type parameters (`Patch[T]` in generic code, which `Array` as a type function on `size` would need: no fields known, and lowering computes only applications written with known arguments); record patterns over a made type naming its fields' names; the fields of a generic record read by a type function (`Patch[Box[Int]]`); a panic inside a type function is reported as not evaluated; `Field.default`.
- **Optional value parameters** (SPEC.md 6.7, `size: usize?`): a type's trailing ones may be left out (`Sized[s64]`, `Sized[s64, 4]`); a value written is checked against the `Option`'s payload type. A type keeps the arguments as written (the checker's types and the tree); unification reads one left out as the type of the atom `None` (`value_arguments.left_out`), and settled types drop those again (`without_left_out`). The parameter reads `Some(n)` or `None`: in a type function (`stored.evaluate.optional_value`) and in a generic function's instance (lowering's `know_optional_values`, so `match size` keeps one arm). Not built: `None` written as the argument (refused: leave it out); optional value parameters of impls and of a contract's methods (only a function's own are known in lowering); a value parameter of another function passed for one (`Sized[T, n]` with `n: usize`); left-out arguments in structural record and function types are not dropped when settled.
- **Arrays of a fixed length** (SPEC.md 12.6, `[n]T`): heap first (user, 2026-12-09). Core's `Array[T, size: usize?]` is one record `{ buffer, start, length }` for `[..]T` and `[n]T`; `[n]T`'s impls (`Finite`, `Index`, `Eq`, `element`, `put`, `to_list`, `to_array`) are their own, written once over the bodies they share with `[..]T`'s (functions generic over `size: usize?`), and its `len` is the type's `n`. A value parameter that is not optional never takes an optional one's argument left out (`PresentBound`), so `impl[T, n: usize] … for [n]T` and `impl[T] … for [..]T` don't overlap. Not built: inline storage (no pointer, no length word) until the backend carries values of more than one word; `xs.to_array[n]()` (a method call with value arguments in brackets is not parsed: `to_fixed_array()` takes its `n` from the type expected, `([3]s64)?`); `[n]T`'s length invariant `length == n` is a law (`fixed_length`), not a refinement of the type, which can't read `size` yet; literals `[1, 2, 3]` as a `[3]T`; views of a `[n]T` (`a[i..j]` goes through `to_array()`); arithmetic in sizes (`[n + m]T`).
- Not built: derives as generic impls, `t.key` and the hashes.
- The keys of functions and constants have no spelling (user, 2026-12-09: left out until derives need them); `.key` reads only a `Type` or a `Field`.

# L7: backend passes, to build

Measured on the compiler building `examples/run/hello` (main at e47e9659): 13.0M blocks, 366 MB allocated.

- **Inlining of small core routines.** 5.35M of the 5.88M `Some` values built come from `List.get` (`core:collections.get`): 4.09M at `u32`, 0.68M at `u8`, 0.58M at `Int`. Inlined into a caller that tests the result at once (`xs.get(i) or d`, `match xs.get(i)`), the `Option` is a bounds test and a branch and is never built. The layout above removes the allocation for `u32` and `u8`; `Int` (0.58M), `String` (0.24M) and other pointers (0.28M) still allocate.
- **`collections.copied`** is the largest allocator by bytes: 49 MB at `u8` and 39 MB at `Int` (88 MB of 366 MB), then 15 MB at `u32`.
- The runtime's big-`Int` results (`add_numbers`, `int_of_wide`) are 1.3M blocks.

# Coarser than the spec

- `proven_removed` (8.11) is stated as the spec writes it (`proven_checks.proven_removed`) and does not hold of `proven_checks`, which is coarser: a check is left out only when every obligation kept for its node is proven, its definition's code hash and the hashes its proofs read still stand, and no loop invariant of its function is open. So a proven obligation's check can stay in the compiled code; no check that is not proven is left out (`checks_removed_only_when_proven`).

# Rung 1's laws are not proven by the kernel (8.6)

SPEC.md 8.6: rung 1 "is not trusted on its own word": its laws are proven by the kernel alone, with written proofs. Today the nine laws of `static_rung` are stated and have no proof: `static_sound`, `refuted_has_counterexample`, `negated_is_negation`, `plus_adds`, `scaled_scales`, `with_fact_keeps_worlds`, `proves_is_sound`, `nothing_known_agrees`, `closed_keeps_worlds`. So every `proven [static]` rests on rung 1's own word until they are proven.

- `verify --assumed` lists the nine as trusted (`verify_command.rung_one_laws`; `tools/kernel-check.sh` counts them). The list is written by hand: a law added to `static_rung` without a proof is added there.
- Under `--rung kernel` each is `unknown: no rung was asked`. With no `--rung`, a law without a proof goes to rung 1 and Z3: that is rung 1 judging itself, and is not what 8.6 asks.
- They are run on generated inputs (`next verify next/compiler-next static_rung --runs N`): a refutation there is a bug in rung 1.

What the proofs wait for, in this order:

1. Integer induction in the kernel's translation, and `while … decreases` read as a recursion over its measure: `static_rung` loops over places of a flat matrix.
2. A model of `Dict` in the kernel (a world's `integers`, `flags` and `makers` are dicts; the translation takes `Dict` as a type with no definition, and `==` on it is refused).
3. `return` inside a loop, and assignment to an element (`mut bound[i] = v`), read by the translation.
4. The nine proofs, the three about values first (`plus_adds`, `scaled_scales`, `negated_is_negation`), then `nothing_known_agrees`, `with_fact_keeps_worlds`, `closed_keeps_worlds`, `proves_is_sound`, and `static_sound` and `refuted_has_counterexample` from those.

## Integer induction in the kernel (left after the first PR)

- `while … decreases` is not read as a recursion over its measure (`translate.entries_of` refuses `While`); functions that call themselves at integers are not translated either. Only laws are.
- A generic law that calls itself at an integer is refused.
- In a proof, `if n == 0 { … } else { law(n: n - 1) }` gives the second branch no fact (`n != 0` is not linear): write `if n <= 0`.
- The lexer's five laws (`lex_render`, `tokens_in_order`, `strings_round_trip`, `numbers_round_trip`, `layout_drops_only_newlines`) wait for the two points above.
- Group induction with a motive per member, and `nonlinear`/`bits` through the solver, are not started.
