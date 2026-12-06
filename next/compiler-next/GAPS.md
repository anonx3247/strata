# Open in the compiler's own tests

`next/tools/check.sh tests` runs `next test` on this package: 128 tests, the laws as tests among them (the lexer's laws over `next/examples`, the parser's shapes, elaborate's accepted and refused samples and the laws of section 3, the printer's round trips over core, std, the samples, the kernel, the prover and this package, the binary format's round trips over generated modules, core and the samples). All pass.

Left from the lab's modules when the `.st` files became the source: the laws' `decreases` clauses (a law has none in SPEC.md 2.3), and the lab proofs of the laws the lab's prover had proven (the laws are stated here, with their proof holes; `verify` is not built yet).

Mocks (SPEC.md 6.10) as the LLVM backend builds them: a test's `cap` parameters and `mock T` are do-nothing values; a do-nothing method gives `()`, `None`, `Ok(())`, the `Err` of a record of zeros, `false`, 0, `""` or a record of zeros. Not built: `with Ghost`, `with Generated`, and the concrete capabilities the runtime is to give tests (`Files` with a temporary folder): a test's `Files` is a mock too.

# Open after text became the source

Module files are canonical text (SPEC.md 2.10) and trees are cached under `.strata/cache/` (section 4). What is not built, or built another way than the spec says:

- `[n]T` (SPEC.md 2.4): core has no `Array`, so the parser and the printer don't have the form.
- The lexer does not read git's conflict markers as tokens (4.9): a file that holds them does not parse. `Conflict` definitions and conflict holes still exist in the tree and the printer; nothing makes one any more.
- `strata rename` (3.1) is not built: a rename by hand is a removal and an addition, and its ids are drawn again.
- Ids are drawn from the package, the module and the place of a name (`renumber.drawn`), not at random, when a module is read for its cache: two commands reading one text at once write the same cache file, so readers need no lock. `edit --seed` still changes the ids of the names it adds.
- The cache's SHA-256 of the text is the 32 bytes after the four offsets of the file's start (4.2 says "in its header"); `encode` writes zeros there and `store.write_cache` puts the hash in.
- A cache is written only for a canonical file, so a cache whose hash is the text's says the file is canonical without printing it. A module read again only because a stamp no longer holds is not printed again: its text is taken as still canonical.
- The pre-commit hook that refuses non-canonical files, and the language server's save, are not built. `fix`, `run`, `build` and `test` reprint; `check` refuses.
- The samples under `elaborate_samples`, `examples` and `kernel-check` are still `NAME.st`: read as text each time, never cached, never checked for canonical form (the refused samples are wrong on purpose).
- The printer's settings for the short type forms are still fields of `Settings` (the tests of the long forms use them); no command sets them.
- `view --types` with the short forms is not read back by any test; `print_round_trip.the_round_trip_laws_hold_with_every_type_written` fails on `samples.two_arenas_return` since #876 and is in `known-failures.txt`.
- Speed, on this package (104 modules, 2.8 MB of text): the first command in a fresh clone takes 128 s: it reads everything from text (about 12 s) and prints every module to compare it with its file (the rest, 0.8 ms a line: the printer); `check` with nothing changed 3.6 s and an `edit` of one body 4.7 s, of which 2.4 s read the package (decoding every cache file 1.3 s, the SHA-256 of every text 0.7 s at 4 MB/s); `view` of one definition 0.2 to 0.5 s; `view` of one module prints its file. An `edit` of one module whose interfaces stay as they were reads only that module and the ones it refers to (`edit_alone`): 0.9 s in a module with no imports, 1.0 to 1.7 s in one with ten or more (about 23 ms for each module read: its cache decoded and its text hashed; core and std read whole, 0.25 s). An edit that changes an interface, changes a body another module unfolds, removes a definition, touches several modules, or is refused is planned with the whole package as before (the refusal is then reported after 4.7 s).
- `merge-file` merges whole definitions by name and leaves the rest to `git merge-file`; it does not check the merge.
- One `edit` at a time per package (the lock); a command that only reads takes no lock.
- `edit` with nothing piped in (the editor), the pager and the pickers (L5); `move`, `new`.
- `view`'s `--core` is `--as-core`: `--core FOLDER` is the driver's interim way to find core.
- `--json` is on `check`, `view`, `edit`; not on `build`, `run`.

# L3: open after tasks

Tasks (SPEC.md 9, 10.3 to 10.5) run through `next/runtime/tasks.c` and the lowering of `scope`, `spawn`, `await`, `select`, `race`, `arena` and `frozen`. What is not built, or built another way than the spec's words:

- **Linux**: the C tests pass in a container (`tools/tasks-linux.sh`): on arm64 plain, under both sanitizers and under seeds; on x86-64, emulated, plain and under seeds (the sanitizers' runtimes do not start under the emulation). The compiler, built on Linux arm64 from the LLVM text the bootstrap gives on macOS, checks itself and builds and runs every example (`tools/linux-check.sh`). Not done on Linux: a bootstrap (the compiler building itself there), the other parts of `check.sh`, x86-64 for the compiler and the examples, and a release.
- **Captures shared by the scope** (10.5): a value a `spawn` captures from outside its scope (bound before the scope began, in the routine the `spawn` is written in; every capture of a `race`'s arm), whose type holds no channel's end, no function, no trait value and no `Owned`, is shared by the scope, uncopied. Any other capture is copied: a value bound inside the scope, and every capture of a `spawn` written in a lambda's body, whose scope is another routine's. Marking a value shared walks its blocks once for a scope.
- **Arenas** (10.3): an arena is a heap inside its task's, with the same counting as anywhere. Its result is copied out at its end; it holds each outer `mut` variable its body names once more while it runs, so no change of one is in place, and one that holds another word at the end is copied out; a `return` copies its value out of each arena it leaves. **There is no write barrier**, and no block is freed uncounted: every drop is emitted inside an arena as outside, so by its end no arena block still owes a count. The barrier has a job only if the release routines are skipped inside an arena (10.3's saving). That takes four pieces, none built:
  1. the runtime's release entry points (`strata_release_last`, `strata_drop`, `strata_drop_closure`) leave a block of the open arena alone;
  2. a barrier on every store of a counted word into a block (`Store` and `Replace` in `llvm_text`: a load of a global and a branch when no arena is open), which records the outside block with its type's release routine, and takes a replaced word off the list;
  3. the same in core's hand-written stores (`collections`' buffers store through `runtime_store` and count by hand);
  4. the arena's end lets go of the list.

  Measured (2026-12-04, macOS arm64) before building any of it: a load of a global and a branch after every store into a block (an upper bound: 42218 places in the compiler, counted words or not) costs the compiler compiling itself 0.9% more instructions (236.9 to 239.1 thousand million; the time is inside the noise, 15.3 s) and 15% more code (6.8 to 7.8 MB). Skipping the release routines inside an arena saves, in a program that only fills and reads lists in arenas, 15% of its instructions (21.6 to 18.4 thousand million) and 17% of its time; memory a body lets go of is then not used again inside that arena. Not needed for correctness.
- **`Owned`** (10.7, to try): `send(move x)` of an `Owned` whose value is one block with memory of its own (64 words or more, holding no other value) moves the block with no copy; anything else is copied. The counting pass does not know `move`.
- **A `spawn` in a lambda's body** goes to the innermost scope its task has open when the lambda runs, not the scope it is written in.
- **Helper threads** run `extern c blocking fn` calls, a file's read and write, a program run by `Process.run` and `read_line`. `strata_descriptor_wait` (kqueue) has no caller in std yet, and there is no `getaddrinfo`.
- **Resources** other than a channel's ends are not closed when a task is stopped (std has none that stay open yet).
- **Under a seed** an `OwnThread` task runs on the one carrier. `next test` sets no seed: `STRATA_SEED` does.
- **A stall's place** (`--stalls`) is the routine running when the stall ended, not the calls when it was first seen, and has no spawn site.
- **A task's record** is freed by its scope's task or by its carrier, whichever lets go last; its stack by its own carrier.
- **`for` over an iterator**: a receiver is lowered, any other `Iterator` is not. `await` takes a task, a list of tasks, and a tuple of those.
- **A value let go of at the end of its basic block**: a sender a `spawn` took closes in the spawner right after the `spawn`; another temporary that holds an end keeps it open to the end of its block.
- The laws of 9.16 and 10.8 are stated in core (`task`, `channel`, `memory`, over `run_model`), not proven: tested by `runtime/tests/run.sh` and `tools/tasks-check.sh`.
- The thread sanitizer's own runtime never returns on `tasks_placed` (a thread 200000 calls deep); with 2000 it passes.
- The check at every function entry and loop back edge costs the compiler 3 to 7% of its own time.

# L2

What REBUILD.md's L2 names for typing (SPEC.md 6.6 to 6.11, 12), tried on main on 2026-12-04 with one small program each. A line says what happens now. The order is the order to build in, most used first.

## Traits (6.6, 6.7)

Built, and refused where the spec refuses: one impl for a trait and a type; the orphan rule, blanket impls included; two traits giving one method name (`Trait.m(x)` says which, and runs); variance, inferred and checked; an open record as a parameter's type, and a record refused as a bound; a trait's `ghost` state, its own `ensures` and its laws, with each impl's `ghost name = e`; a trait refused as a type when a method gives a `Self` or has type parameters; methods through a bound; a `distinct` type without its base's impls.

Open:

1. **A trait value does not run.** `fn pass(value: Shown)` called with a record, or `value: Shown = p`, checks, and the backend then says "the lowered program is not well formed: strata$release<…>". Every trait value is behind this.
2. **A trait value of a type without a tag** (a number, a text, a `Bool`, a tuple): a variable of such a type passes the check; a literal does not (`shown(thing: 4)`: "`Named` is expected, found `_`"), and no impl can be written for a tuple.
3. **A type's own method and a trait's method of one name** are both accepted; the spec makes the second an error where it is declared.
4. **A parameter with a default that an impl adds** runs on the type; through a bound the backend refuses the program (`through#…<…>` is not well formed).
5. **`Eq` and `Hash` of a type holding a function**: `a == b` on a record with a function field, and `Dict[K, V]` with such a `K`, are accepted. A function compared with a function is refused.
6. **`x.hash()` written as a call** is accepted and the backend has no impl for it, for any type; a record or a tuple as a `Dict`'s key or in a `Set` works.
7. **`Ord`** has no default for `gt` and `ge` (12.3 writes them from `lt` and `le`), and `Low < High` on two atoms of one sum finds no impl: the operands keep their members' types.
8. **`derive`** is reported as not built (`derive Ord`, `derive Add for distinct type`): it needs `comptime`.
9. **A law's proof in an impl** (`law name by …`) is reported as not built.
10. **The underscore rule** (5.6) is checked on fields and variables only: a function, a constant, a law, a test, a module or a package named with a leading `_` is accepted.

## Capabilities and mocks (6.9, 6.10)

Built: `Capability`; a named record refused a capability field; a structural record of capabilities as one `cap` parameter, each field counted on its own; a lambda refused a captured capability and given a `cap` parameter; `cap` and `mut` marks asked for and checked; a capability passed and never used; a capability that changes state of its own lent to one task at a time; `mock T` in a test and for a test's `cap` parameters; a mock outside a test, and a mock of a method without a zero, refused.

Open:

11. (built) A do-nothing method gives an empty `List`, `Set` or `Dict`, and a tuple of its elements' zeros.
12. **`mock T with Ghost`** and **`with Generated`**: the backend says they are not built, and a test's read of the mock's ghost state (`ledger.total`) finds no field.
13. **A test's concrete capabilities** (`Files` with a temporary folder, `Clock`, `Random`): each is a do-nothing mock.
14. **Pure functions**: purity is not worked out, and `view` does not show it.
15. **`assumed`** is not tried here: where it may be written belongs with the prover's contracts.
16. From tasks (L3, listed so they are not lost): a lambda that spawns bound to a name; a lent capability given back at `await` and not only at the scope's end; a use after `close` of a captured sender in the same task.

## Values (6.11, 12)

Built: `mut` belonging to the variable, the marks, overlapping `mut` arguments refused; `Dict` and `Set` with their literals, `dict` and `set`, every method of 12.6, and `for` over each; lambdas with captures taken when made, returned, stored in a record's field, passed where a function type is expected, with a block as a body; a capture refused an assignment; list comprehensions over lists, nested and with several `for`; `Display` and `Debug` of records, sums, tuples, `Option`, `distinct` types and a type's own impl; `for` over a type's own `Iterator` or `Iterable`.

Open:

17. (built) `Display` of a `List`, a `Dict` or a `Set` is its `Debug`: the literal, its items shown by their `Debug` (`["a"]`, `Dict { "a": 3 }`). The spec says nothing of a collection's `Display`.
18. **A comprehension over anything but a list**: `[n * n for n in 0..4]`, over a `Set` and over a `Dict` are refused ("`Range[_]` has no method `map`"): the comprehension is stored as a call of the list's `map`.
19. **`for c in text`** over a `String` is refused: `String` implements no `Iterable`.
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
- `fix` on a package holding a conflict reprints its other modules, then stops with the list of conflicts.
- The printer writes the labels `ours`, `base` and `theirs`, whatever git wrote; a module holding markers is never reprinted or cached, so its file keeps git's labels until an edit.

## Open after `rename` and the pre-commit hook

- `rename` renames a definition (`module.name`), a variant (`module.Type.Variant`), a field (`module.Type.field`, `module.Type.Variant.field`), a method (`module.Type.method`) and a parameter (`module.function.parameter`). A local, a type parameter and a module are not renamed by it. It prints again every module that refers to the renamed one, which is slow for a module many use (the printer, 0.8 ms a line).
- Closed, not reproduced: changing `proof_cache.load`/`save` in place was reported to leave `ProofCache` as `?` in the interfaces of `ladder` and `verify`. With the two functions named `load` and `save` again, the package reads from text with no cache and checks, with this build and with the shared seed. The report predates the fix that stopped a module out of canonical form being elaborated a second time (#904), which gave the same kind of unknown key.
- The pre-commit hook checks the files of the working tree, not the staged ones, and checks each whole package a staged module file is in. A hook someone else wrote is left as it is.
- `setup-git` still sets `merge-file` as the merge driver every time; SPEC.md 14.3 makes that a choice.
- Found on the way: the printer writes `shapes.area(4)` as `area(4)` when `area` is imported too, which leaves `use shapes` unused; `check` then says ok from the cache while `run` reports the unused import.

# Spec laws not yet stated

Every law SPEC.md names is stated in the code under its name (`grep -rw 'law NAME' next/`), in the module it is about, except these. Each waits for a definition that does not exist yet; none is stated in a weaker form.

- `sugar_choice` (2.11): the printer chooses a sugar inside each form's printing (`print_expressions`, over `sugar_readers.read`); no function gives the text chosen for one node, and none reads one node's text back (`parse_node`, `elaborate_in`).
- `binder_in_scope` (3.1) and `one_meaning` (5.3): `in_scope` (5.4) has no definition on stored trees. `elaborate` keeps its scopes on the written tree, in its state; `command_holes.walk_scope` covers blocks, arms, lambdas and loops only. The test `laws.violations` checks that a binder comes before its use.
- `every_binder_named` (3.2): `made_by_sugar` has no definition: a stored binder a sugar introduced is known only by having no name.
- `stored_is_typed` (3.8): there is no `well_typed` over stored trees; a stored definition is checked by printing it and elaborating the text again (`stored_round_trip`).
- `proofs_outside_hashes` (4.11) and `certificate_replays` (8.11): certificates (4.8, 8.8) are not built.
- `printed_names_resolve` (5.9): names are resolved inside `elaborate`, on written names and its state; there is no `resolve(module, definition, at, name)` to ask.
- `rename_keeps_proofs` (8.11): the proof cache names a definition by its name (`CachedVerdict.definition`), not by its key, so there is no `verdict_in` that asks for one obligation's verdict before a rename and after it.
- `one_impl`, `one_target` (6.12): no function gives the impls for a trait and a type, or a call's targets: `elaborate.package_problems` compares the impls pairwise, and `infer` settles a call's target as it goes.
- `matches_exhaustive` (6.12): `patterns.uncovered` reads shapes made from written patterns; nothing reads the shapes of a stored `Match`.
- `sum_members_disjoint` (6.12): `disjoint` of two types has no definition (rule R1 is checked on members' keys).
- `hash_read_is_current` (6.12): reading a definition's hash at compile time is not built.
- `values_have_their_types`, `narrowing_holds` (6.12), `pure_is_deterministic`, `values_never_change`, `floats_stay_finite`, `in_place` (7.8), `proven_holds` (8.11), `memory_invisible` (10.8): these are about runs of a program against section 7's model, and there is no model of evaluation (`Run` with `value_at`, `evaluates`, `call`): `core.run_model` covers what the C runtime does with tasks, channels and blocks, by time.
- `fuzz_only_pure` (11.4): `verify_command` picks what to fuzz inline (`harmless`, which is `purity.pure_functions`); `purity.pure_is_pure` states that such a function reaches no extern that isn't pure.
- `notes_agree`, `handles_are_capabilities`, `released_once`, `send_respected`, `cstrings_hold_no_nul` (11.4): foreign notes, Python and Rust handles and `CString` are not built. `versions_agree` (11.2) is the spec's example over SQLite, which std does not bind.
- `presentation_only`, `picker_given_up` (14.7): colour, paging and pickers are not built.
- `weak_never_keeps` (10.8): `Weak` and `Shared` (10.6) are built late.
- `freezing_keeps_values` (10.8): freezing is the block `frozen e as name { … }`, not a function `freeze`, and a value has no `size` to ask.

## Open after the kept annotation

- The printer keeps `(e: T)` around a call of a function with a type parameter that only its result names, where the printer knows of no expected type. The printer does not follow the expected type everywhere inference does (an operand of an operator, an assigned value, a receiver), so such a call there is written with its type even when inference would have had it.
- A binding written with a type that inference would give anyway still loses it (`pattern: Int? = if …` becomes `pattern := if …`); the tree is the same.
- Other forms whose type only an annotation settles (a literal of a type that is not the default, an empty list) are not covered by this rule: none was seen to lose its meaning, and none is tested.
- The contracts of `print_expressions.operand` and the law `looser_operand_is_parenthesized` are not proven: `verify` gives `unknown: not encoded` for them (a `mut` argument after a call, forms the encoder does not read: `value`, `matches`; a parameter with refined parts), here and before this change. The premise added for the kept annotation is checked only when the tests run.

# L4: layout, to build

- **A general niche rule in `wrapper_of`** (`lower.strata`). A sum's member that wraps a value is held as the value itself whenever the payload's type has a word it can never be, and that word stands for the other member: an odd word, a pointer, a value out of a refinement's range. Built so far: a machine integer of at most 32 bits, held in the member's word beside the tag. Not built: a pointer payload held as the pointer (the shared `strata$tag` would have to know the static type, since it would read the payload's own tag), and refined integers. Exceptions: payloads that use every bit pattern (`s64`, `u64`, `Int`), and nested options, which need two different `None`s.
- **A refined integer held in the smallest width its range needs.** `Int where 0 <= it < 10` as a `u8`, or as 4 bits in a `Packed` record or an array. `a + b` on refined values gives an `Int`. Where a refined result is expected, the operation is refused unless the bound is proven: nothing is refined back for free. Narrow arithmetic applies only where the result's range is known from proven bounds (an interval for each expression); anywhere else it is ordinary `Int` arithmetic. The type's out-of-range values give an option over it a niche for free.
- A `distinct` type that wraps a narrow integer is still a block: its word is reached as a field's place (`field_place`) in the reads, writes and `mut` paths.

# L7: backend passes, to build

Measured on the compiler building `examples/run/hello` (main at e47e9659): 13.0M blocks, 366 MB allocated.

- **Inlining of small core routines.** 5.35M of the 5.88M `Some` values built come from `List.get` (`core:collections.get`): 4.09M at `u32`, 0.68M at `u8`, 0.58M at `Int`. Inlined into a caller that tests the result at once (`xs.get(i) or d`, `match xs.get(i)`), the `Option` is a bounds test and a branch and is never built. The layout above removes the allocation for `u32` and `u8`; `Int` (0.58M), `String` (0.24M) and other pointers (0.28M) still allocate.
- **`collections.copied`** is the largest allocator by bytes: 49 MB at `u8` and 39 MB at `Int` (88 MB of 366 MB), then 15 MB at `u32`.
- The runtime's big-`Int` results (`add_numbers`, `int_of_wide`) are 1.3M blocks.

# Coarser than the spec

- `proven_removed` (8.11) is stated as the spec writes it (`proven_checks.proven_removed`) and does not hold of `proven_checks`, which is coarser: a check is left out only when every obligation kept for its node is proven, its definition's code hash and the hashes its proofs read still stand, and no loop invariant of its function is open. So a proven obligation's check can stay in the compiled code; no check that is not proven is left out (`checks_removed_only_when_proven`).
