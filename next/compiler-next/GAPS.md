# Open in the compiler's own tests

`next/tools/check.sh tests` runs `next test` on this package: 128 tests, the laws as tests among them (the lexer's laws over `next/examples`, the parser's shapes, elaborate's accepted and refused samples and the laws of section 3, the printer's round trips over core, std, the samples, the kernel, the prover and this package, the binary format's round trips over generated modules, core and the samples). All pass.

Left from the lab's modules when the `.st` files became the source: the laws' `decreases` clauses (a law has none in SPEC.md 2.3), and the lab proofs of the laws the lab's prover had proven (the laws are stated here, with their proof holes; `verify` is not built yet).

Mocks (SPEC.md 6.10) as the LLVM backend builds them: a test's `cap` parameters and `mock T` are do-nothing values; a do-nothing method gives `()`, `None`, `Ok(())`, the `Err` of a record of zeros, `false`, 0, `""` or a record of zeros. Not built: `with Ghost`, `with Generated`, the zero of a collection or a tuple, and the concrete capabilities the runtime is to give tests (`Files` with a temporary folder): a test's `Files` is a mock too.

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
