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
2. `elaborate/`: names and types, from the written tree to the stored tree (SPEC.md 5 and 6). Modules are opened in the order of their imports; each interface is elaborated, then each body.
3. `verification/`: obligations (`obligation/`), the ladder (`static/`, `smt/`, `kernel/`), fuzzing (`fuzz/`), the proof cache and certificates.
4. `backend/`: the stored package lowered to a mid-level IR (`lower/`, `mir/`), with reference counts inserted and the passes that remove them, printed as LLVM IR (`llvm/text`), then compiled by LLVM and linked with the runtime (`llvm/link`).

`print/` writes a stored module back as canonical text (`strata fmt`, `view`, `edit`). `storage/` and `package/` read and write the files: module files are text, the source; trees are kept in memory only. `foreign/` is the C header importer (`bind-c`). `laws/` states SPEC.md's laws as checks over a stored package.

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
