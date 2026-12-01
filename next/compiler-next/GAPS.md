# Open in the compiler's own tests

`next/tools/check.sh tests` runs `next test` on this package: 128 tests, the laws as tests among them (the lexer's laws over `next/examples`, the parser's shapes, elaborate's accepted and refused samples and the laws of section 3, the printer's round trips over core, std, the samples, the kernel, the prover and this package, the binary format's round trips over generated modules, core and the samples). All pass.

Left from the lab's modules when the `.st` files became the source: the laws' `decreases` clauses (a law has none in SPEC.md 2.3), and the lab proofs of the laws the lab's prover had proven (the laws are stated here, with their proof holes; `verify` is not built yet).

Mocks (SPEC.md 6.10) as the LLVM backend builds them: a test's `cap` parameters and `mock T` are do-nothing values; a do-nothing method gives `()`, `None`, `Ok(())`, the `Err` of a record of zeros, `false`, 0, `""` or a record of zeros. Not built: `with Ghost`, `with Generated`, the zero of a collection or a tuple, and the concrete capabilities the runtime is to give tests (`Files` with a temporary folder): a test's `Files` is a mock too.

# Open after module files and the first commands

`next/tools/check.sh store` stores copies of `core`, `std` and this package as module files and builds the compiler from the files alone: the same LLVM text as the build from text. `next check --full` on those copies reads every stored module again from its printed text (SPEC.md 2.11, `stored_round_trip`); it holds for every module but these, each the printer's or elaborate's to settle:

1. `verify`: the printed text names a type through its module (`smt_terms.TermError`) where a variable of the module's name is in scope ("no type `TermError` is in that module"; `declare` had the same with `world.ModelInfo`, and now imports the name).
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

# Open after tasks

Tasks (SPEC.md 9, 10.3 to 10.5) run through `next/runtime/tasks.c` and the lowering of `scope`, `spawn`, `await`, `select`, `race`, `arena` and `frozen`. What is not built, or built another way than the spec's words:

- **Linux**: the epoll poller woken through an eventfd and the Linux signal contexts are written and were never compiled or run (no Linux at hand). The x86-64 switch routine ran every C test as a macOS x86-64 program; Linux on arm64 uses the routine macOS on arm64 does.
- **Captures shared by the scope** (10.5): a captured value whose type holds no channel's end, no function, no trait value and no `Owned` is shared by its scope, uncopied; any other is copied. Marking a value shared walks its blocks once for a scope.
- **Arenas** (10.3): an arena is a heap inside its task's, with the same counting as anywhere. Its result is copied out at its end; it holds each outer `mut` variable its body names once more while it runs, so no change of one is in place, and one that holds another word at the end is copied out; a `return` copies its value out of each arena it leaves. **There is no write barrier**, and no block is freed uncounted: every drop is emitted inside an arena as outside, so by its end no arena block still owes a count. The barrier has a job only if the release routines are skipped inside an arena (10.3's saving). That takes four pieces, none built:
  1. the runtime's release entry points (`strata_release_last`, `strata_drop`, `strata_drop_closure`) leave a block of the open arena alone;
  2. a barrier on every store of a counted word into a block (`Store` and `Replace` in `llvm_text`: a load of a global and a branch when no arena is open), which records the outside block with its type's release routine, and takes a replaced word off the list;
  3. the same in core's hand-written stores (`collections`' buffers store through `runtime_store` and count by hand);
  4. the arena's end lets go of the list.
- **`Owned`** (10.7, to try): `send(move x)` of an `Owned` whose value is one block with memory of its own (64 words or more, holding no other value) moves the block with no copy; anything else is copied. The counting pass does not know `move`.
- **A `spawn` in a lambda's body** goes to the innermost scope its task has open when the lambda runs, not the scope it is written in.
- **`task_stack` in `strata.toml`** is not read: `STRATA_TASK_STACK` and `spawn(stack: …)` set a stack's size.
- **Helper threads** run `extern c blocking fn` calls. The runtime's own file reads and writes, a program run by `Process.run`, and `read_line` still hold their carrier; `strata_descriptor_wait` (kqueue) has no caller in std yet, and there is no `getaddrinfo`.
- **Resources** other than a channel's ends are not closed when a task is stopped (std has none that stay open yet).
- **Under a seed** an `OwnThread` task runs on the one carrier. `next test` sets no seed: `STRATA_SEED` does.
- **A stall's place** (`--stalls`) is the routine running when the stall ended, not the calls when it was first seen, and has no spawn site.
- **A task's record** is freed by its scope's task or by its carrier, whichever lets go last; its stack by its own carrier.
- **`for` over an iterator**: a receiver is lowered, any other `Iterator` is not. `await` takes a task, a list of tasks, and a tuple of those.
- **A value let go of at the end of its basic block**: a sender a `spawn` took closes in the spawner right after the `spawn`; another temporary that holds an end keeps it open to the end of its block.
- The laws of 9.16 and 10.8 are stated in core (`task`, `channel`, `memory`, over `run_model`), not proven: tested by `runtime/tests/run.sh` and `tools/tasks-check.sh`.
- The thread sanitizer's own runtime never returns on `tasks_placed` (a thread 200000 calls deep); with 2000 it passes.
- The check at every function entry and loop back edge costs the compiler 3 to 7% of its own time.
