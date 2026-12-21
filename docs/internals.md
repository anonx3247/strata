# Internals

How the `strata` command is built. It is written in Strata, in `compiler/`, and built by an earlier `strata` (`tools/bootstrap.sh`).

## Layout

- `compiler/`: the `strata` command. `main.strata` reads the command line; each command is a module of `command/`.
- `core/`: the types and functions every program sees without an import: numbers, text, lists, dicts and sets (`collections`), errors, tasks and channels, the page allocator (`pages`), and the C runtime's declarations (`runtime`).
- `std/`: the standard library ([std/](std/README.md)).
- `runtime/`: the C runtime, `runtime.c` (counted blocks and what `core.runtime` declares) and `tasks.c` (carriers, scheduling, the poller). New run-time behaviour goes in core or in lowering, not here.
- `examples/`: the programs `tools/check.sh` builds and runs (`examples/run`), and the language samples.

## The pipeline

A command reads a package and its dependencies, then:

1. `syntax/lex` and `parse/`: each module's text into the written tree, with every sugar in its core form (SPEC.md 1 and 2).
2. `typecheck/`: names and types, from the written tree to the stored tree (SPEC.md 5 and 6). Every module's names are collected, then each interface is elaborated, then the types that type functions make, then each body once, in parallel over the modules. Types are numbers in a table. A node is written with its final number and type; one whose type later code decides is marked, and filled in at the end of its definition.
3. `verification/`: obligations (`obligation/`), the ladder (`static/`, `smt/`, `kernel/`), fuzzing (`fuzz/`), the proof cache and certificates.
4. `backend/`: the stored package lowered to a mid-level IR (`lower/`, `mir/`), with reference counts inserted and the passes that remove them, built into LLVM modules through LLVM's C API with no IR text (`llvm/builder`), compiled by LLVM inside the compiler (`llvm/in_process`) and linked with the runtime (`llvm/link`).

`print/` writes a stored module back as canonical text (`strata fmt`, `view`, `edit`). `storage/` and `package/` read and write the files: module files are text, the source; trees are kept in memory only. `foreign/` is the C header importer (`bind-c`). `laws/` states SPEC.md's laws as checks over a stored package.

## Precompiled core and std (`run --jit`)

`run --jit` compiles core and std once, apart from any program, and links each program against them. `backend.lower.lower_library` lowers every function of core and std that takes no type parameter, with what they call; the library is counted, compiled at `-O0` with fast instruction selection, and joined by `ld -r` into one object. Its C functions are declared `extern_weak`, so a C function no library defines is null rather than an error. A program is then lowered with the library's layouts as given; it calls the library's routines by name and lowers only its own code and the instances the library lacks, as `weak_odr`. `test` lowers its tests the same way, compiles them once into an object, and links that object with the library in a JIT for each test. A program that needs a layout or a count of the library's that the library did not settle on (a std record it holds in a sum, a kept parameter it hands an uncounted value) is lowered whole instead; `$STRATA_PRECOMPILED_LOG` names a file that notes each such run. `$STRATA_WHOLE_JIT` lowers every program whole; so do `--debug` and `--check-invariants`. Builds (`build`, `run` without `--jit`) never use the library.

The library lives in `~/.cache/strata/precompiled/KEY/`, KEY the SHA-256 of core's and std's store keys, the compiler's identity, the code generation and the checks left out of them. Nothing evicts it. The folder holds three files:

- `library.o`: the relocatable object.
- `symbols`: a first line `strata-symbols 1`, then one line per routine, its fields split by tabs: `NAME PARAMETERS RESULT RESULT-KIND LENDS KEPT`. NAME is the routine's name, which is its symbol, but for core's page allocator's `core:pages.strata_…#N`, whose symbol is `strata_…`. PARAMETERS is the parameters' types split by commas; RESULT one type. A type is `w` (a word), `W` (a wide integer), `aN` (an aggregate of N words), `b` (a bit) or `n` (nothing). RESULT-KIND is `-`, or the name of the routine that releases the result. LENDS is `1` when the result is lent. KEPT is the positions of the parameters the routine keeps, split by commas.
- `layouts`: a first line `strata-layouts 1`, then lines split by tabs: `boxed TYPE` (a payload type whose `Some` is held in a block), `tagged MODULE#ID` (a record whose values are blocks holding their tag), `parts RELEASE WORD RELEASE …` (a counted aggregate's counted words) and `owned RELEASE` (a release routine of an `Owned` kind).

`backend.mir.library` writes and reads both files; a change to either format changes its version line.

`repl` runs its entries against the same library in one JIT kept for the session (`backend.live_program`). Core and std are loaded once; each entry's program, its package named `repl` and the entry's number so its routines never clash with an earlier entry's, is checked against them, lowered and added to the JIT as one module whose entry routine is named after the entry, with no `main`. The runtime is started once, on the repl's thread. Each entry is called in a copy of the process (`fork`), so a program that panics or exits ends the copy, not the repl; it prints to the terminal itself. The definitions kept are lowered again with each entry, which costs little next to keeping each entry's code callable under stable names. When the session cannot start, or `$STRATA_REPL_SUBPROCESS` is set, each entry runs `strata check` or `strata run --jit` instead.

## Costs

- A heap block is reference counted: an increment per copy and a decrement per drop. Lowering changes a value held once in place and drops the counting around it; `tools/count-operations.sh` counts the operations left.
- Blocks come from `core.pages`: one region reserved at start, cut into 64 KiB pages. A small block (up to 16 KiB) is a slot of a page of one size class, a larger one a run of pages, one past 1 MiB mapped on its own. Each task, and each arena, has a heap of its own, so allocating takes no lock; free pages wait in lock-free shared pools.
- A task is a small stack on a carrier thread, one carrier per core. A blocking call goes to a helper thread; network waits go through the carrier's kqueue poller.
- A plain build keeps every check not proven in `strata.proofs`; `--release` verifies first, links the program whole and drops what nothing reaches.

## Building it

`tools/bootstrap.sh` builds `target/strata` with a seed (`STRATA_SEED`, else `~/.cache/strata-next/seed`): stage 1 is the seed's build of `compiler/`, stage 2 stage 1's, and the two LLVM texts must be the same bytes (stage 3 when the seed is older). One stage by hand:

```sh
SEED build compiler --core core --std std --runtime runtime/runtime.c -o target/stage1/strata
```

It needs LLVM, clang and lld; `tools/release.sh` bundles them into the release.
