# Strata

Contract programming for mortals.

Strata is a strongly and statically typed, compiled, opinionated programming language. Express the high-level invariants, relationships and rules your program follows, and prove your program respects them.

```strata
type Tree[T] =
  | Leaf
  | Node { left: Tree[T], value: T, right: Tree[T] }

fn mirror[T](_tree: Tree[T]) -> Tree[T] {
  match _tree {
    Leaf => Leaf,
    Node { left, value, right } => Node { left: mirror(right), value, right: mirror(left) },
  }
}

/// Mirroring twice gives the tree back.
law mirror_twice[T](tree: Tree[T])
  holds mirror(mirror(tree)) == tree

fn divide(_n: s64, divisor: s64 where it != 0) -> (quotient: s64, remainder: s64)
  ensures quotient * divisor + remainder == _n {
  (_n / divisor, _n % divisor)
}
```

- **Contracts and laws**: state what must hold, and the compiler proves it, statically, with an SMT solver, or with a written proof.
- **Preconditions and postconditions**: refinements in types and `requires`/`ensures` on functions, instead of flaky unit tests.
- **Explicit effects**: anything that touches the outside of the program is a capability, passed as an argument, so you always know what a function can touch.
- **Structured concurrency**: safe, explicit, uncoloured concurrency with scopes, tasks and channels.
- **Manual memory when you need it**: reference counted by default, with owned values, arenas and shared references when you need the performance.

## Why

Proofs are better than tests, and automatic proofs are even better. Agentic programming is here to stay, and a force multiplier only so far as we trust what it does: code must stay legible, and we must rely on proofs of high-level laws rather than thousands of AI-generated unit tests.

The philosophy of Strata is to write clear, procedural code, to be explicit about your assumptions and guarantees everywhere, and to use types, laws and contracts to ensure your code is correct. The full manifesto is in the [introduction](https://strata-lang.dev/docs/).

## Install

On macOS (Apple silicon):

```sh
curl -fsSL https://strata-lang.dev/install.sh | sh
```

This installs the compiler and toolchain to `~/.strata`; you may need to add `~/.strata/bin` to your `$PATH`.


## Hello, world

`main.strata` in a folder with a `strata.toml` holding `[package]` and `name = "hello"`:

```strata
use std.io.Console

fn main(cap console: Console) {
  console.print("hello, world")
}
```

```sh
$ strata run hello
hello, world
```

## Learn more

- [The docs](https://strata-lang.dev/docs/): the language, page by page.
- [SPEC.md](SPEC.md): the language.
- [REBUILD.md](REBUILD.md): how it was rebuilt, layer by layer, and what comes next.
- [CLAUDE.md](CLAUDE.md): how to build Strata from source and work on it.

# Working on Strata

Everything here is written in Strata, as canonical text in `NAME.strata` module files (SPEC.md 2.10); the compiler builds itself. The folders: `compiler/` (the `strata` command), `core/`, `std/`, `runtime/` (the C runtime), `examples/`, `elaborate_samples/`, `kernel-check/`, `tools/`.  `docs/` describes what is built, `site/` is strata-lang.dev; `editors/` holds the tree-sitter grammar, its Helix setup and the VS Code extension.

### Build and check

- `tools/bootstrap.sh` builds the compiler with itself, to `target/strata`. A seed `strata` binary (`$STRATA_SEED`, else the worktree's last build, else `~/.cache/strata-next/seed`) builds `compiler` through LLVM (stage 1), stage 1 builds it again (stage 2, `target/strata`), and the two LLVM texts must be the same bytes; when the seed is an older compiler and they differ, stage 3 must give stage 2's text. `STRATA_UPDATE_SEED=1` makes the result the shared seed. With no seed the bootstrap stops. Core's `flat.strata` needs a seed from main at or after #1826 (made types, `Flat[T, Kept]`): main's own compiler builds it.
- **What a machine needs**: `clang` (on a Mac, the Xcode command-line tools), which compiles the runtime and links; Homebrew's `llvm`, whose `libLLVM` the compiler is linked with (it builds and compiles the LLVM modules in process) and whose `clang` (`$STRATA_CLANG`) compiles the runtime to bitcode for `--release`; `perl` (the clock of `strata verify --times`); `z3` for `strata verify` (`--z3 PATH`, `$STRATA_Z3`, `~/.strata/lib/strata/z3`, or one on the PATH). The lab's `strata` (the tag `last-lab`) is needed only to make a seed from nothing.
- **A seed from nothing**: the tag `next-lab-front-end` is the last commit with the front end in the lab's language (then the rebuild lived in `next/`, the compiler in `next/compiler-next`, its binary named `next`). There the lab's `strata` (0.5.8) builds that front end, which builds that commit's `compiler` through the lab backend; that compiler is a seed:
  ```
  git worktree add --detach /tmp/next-seed next-lab-front-end
  (cd /tmp/next-seed/next/compiler && mkdir -p target && strata build --no-verify -o target/next0)
  NEXT_CORE=/tmp/next-seed/next/core NEXT_STD=/tmp/next-seed/next/std \
    /tmp/next-seed/next/compiler/target/next0 build /tmp/next-seed/next/compiler-next -o /tmp/next1
  STRATA_SEED=/tmp/next1 tools/bootstrap.sh
  ```
  It is an older compiler, from before counting: its first build of the compiler needs `STRATA_BUILD_MB=8000`, and the bootstrap may take three stages. Whether it still builds today's source was last tried when the tag was made; copying a seed from a machine that has one is the sure way.
- **Packages**: a package is a folder with a `strata.toml`: `[package]` gives its `name`, `[dependencies]` its path dependencies (`money = { path = "../money" }`, SPEC.md 5.1). Every command loads core, std when its folder is there, then the dependencies, each once and before the package that lists it; a package names only core, std and the packages it lists itself. `core` and `std` are every package's and are never listed; `--core` and `--std` say where they are. Git dependencies and `strata.lock` are not built.
- `tools/check.sh` is what to run before a pull request: it builds the compiler if it isn't built (`BUILD=1` builds it again), then runs its parts; `tools/check.sh PART` runs one. `check`: `fmt --check` and `strata check` on core, std and compiler. `packages`: the sample packages with dependencies. `examples`: each program of `examples/run` built and run against its expected output and exit code, again with freed blocks poisoned, and with blocks counted. `kernel`: `tools/kernel-check.sh` (the kernel's goals, `examples/laws` proven, `examples/laws-refused` not). `tests`: `strata test` on the examples with tests and on `compiler`, whose failures must be exactly `compiler/known-failures.txt`. `storage`: edits, canonical form and merges of module files. `reproducible`: an example built twice gives the same bytes. `integration`: the integration tests. The header of `tools/check.sh` says each part in full.
- **Proofs are committed** (SPEC.md 8.7): `compiler/`, `core/` and `std/` each keep their verdicts in `strata.proofs`, keyed by each definition's code hash and stamp, the hash of the obligation's statement, and the version of the prover's part that decided it (`compiler/verification/prover_hash.strata`: the hashes of the code hashes of the static rung, the SMT encoding, the kernel, the walker and the whole prover, so reprints and comments keep them; `tools/prover-hash.sh --write` writes them and `tools/check.sh check` checks). A PR that changes proven code refreshes the file of its package: `tools/refresh-proofs.sh PACKAGE [MODULE...]` runs `verify` module by module (under `.claude/guard.sh`, 300 s each) and proves only what changed. `verify` writes the file after each definition and never keeps a timeout, so a run stopped part way loses nothing and the next run goes on from there. A change to one part of `compiler/verification` reopens only the verdicts that part gave, and the unknowns. The file is binary: on a merge conflict take either side (`git checkout --theirs PACKAGE/strata.proofs`) and refresh it.
- `strata check|view|edit|fix|build|run|test|verify|dump FOLDER`: `--core FOLDER` (`$STRATA_CORE`, else `core`), `--std FOLDER` (`$STRATA_STD`, else `std` beside core), `--runtime FILE` (`$STRATA_RUNTIME`, else `runtime/runtime.c`). `build`, `run` and `test` go through LLVM; `--backend llvm` is accepted and changes nothing. A build's `-o` goes outside the package folder, or under its `.strata`. `--check-mir` (or `STRATA_CHECK_MIR` set) checks the lowered program is well formed before its LLVM modules are built: names defined once, each value fitting where it is used, counts balanced, the entry's signature. It finds compiler bugs, not program errors, so it is off by default; `tools/check.sh` turns it on.

- **Text is the source** (SPEC.md 2.10, section 4). A module is its text file, `NAME.strata` (a folder's own module is `module.strata`), in the printer's one form; only text is committed. Every command reads each module from its text and elaborates it. The elaborated trees of a package are kept in the store, `~/.cache/strata/store`, keyed by the hash of the package's files and the compiler's own file, so a command reads again only what changed; `check`, `build` and `verify` write the entries they miss. An entry also holds, for each top-level definition, the keys its code refers to: `verify` with a selector decodes only the modules holding definitions the selection can reach (`package/reach`). `--no-store` or `STRATA_STORE=off` reads every module again.
- **Canonical files.** Only `strata fmt FOLDER` prints modules: it reprints each module file that is not what the printer writes for it, and names it; `strata fmt FOLDER --check` names them, writes nothing and exits with 1. `check`, `run`, `build` and `test` read the tree of the text as written, canonical or not, and print nothing. `edit` writes canonical text. The pre-commit hook of `setup-git` and `tools/check.sh` run `fmt --check`, so committed files stay canonical: after changing a file by hand, run `strata fmt`.

- Reading the sources: they are text; search them with any text tool. `strata view FOLDER MODULE.name` prints one definition (`-l 1` its interface), `strata view FOLDER --split DIR` every module with what a view adds (`--types`, `--as-core`).
- The first command in a fresh clone or worktree reads every module from text and prints each to compare it with its file (about two minutes for `compiler`); after that only what changed is read again.
- After a merge or a pull, the next command reads again each module whose text changed and each module with a stamp that no longer holds (it used a definition whose interface changed), and reports what no longer checks.

### Tests

A `test` takes capabilities as `cap` parameters (SPEC.md 6.10): std's `Files` is the files of a temporary folder (the runtime makes it under `$TMPDIR`, the test's program works in it, and it is removed when the program ends), std's `Clock` is a `VirtualClock`, and any other is a do-nothing mock; `mock T` makes one in a body. An `integration test` gets the real ones: the files of the folder it runs in, the console, the process. `strata test FOLDER [FILTER]` runs the plain tests; `--integration` runs both kinds. The tests are lowered once, against the precompiled core and std as `run --jit` lowers a program, and compiled into the object `.strata/tests.o`; each test then runs in a process of its own (`strata test-run`), which the JIT links and runs it in. No executable is built, and no built program holds a test. Which capabilities a test gets is fixed when it is lowered. `check.sh tests` runs the plain tests, `check.sh integration` both. A plain test's tasks run on one carrier, in an order a seed gives (SPEC.md 9.7): the run draws a number, the test at position P gets that number plus P, and a failed test's output ends with its seed. `--seed N` gives every plain test the seed N, which replays that order. An integration test's tasks run as a program's do.

### `--json`

Every command takes `--json`: what it says goes to standard output as JSON objects, one a line. The exit code is the same with or without it. A mistake in the command line itself (exit 2) is text on standard error.

- A problem, from any command: `{"file": F, "line": N, "column": N, "message": M}`, or `{"message": M}` when it has no place.
- `check`: `{"package": NAME, "modules": N}`, or its problems.
- `view`: one object for each definition, `{"module": M, "name": NAME, "kind": K, "public": BOOL}`, with `"text": TEXT` at level 1 and 2. `kind` is `fn`, `type`, `trait`, `impl`, `let`, `law`, `test`, `extern` or `conflict`.
- `holes`: for each hole `{"module": M, "definition": NAME, "hole": NAME, "choices": N, "goal": TYPE, "scope": [{"name": NAME, "type": TYPE}…], "interface": TEXT}` (`hole` is empty and `choices` is the number of sides for a merge conflict).
- `doc`: for a module `{"module": M, "doc": [LINE…]}`, then for each public definition `{"module": M, "name": NAME, "kind": K, "public": BOOL, "doc": [LINE…], "interface": TEXT}`; for one definition the same object with `"laws": [{"module": M, "name": NAME, "text": TEXT}…]` and `"tests": […]`, those that mention it.
- `edit`: `{"written": [FILE…], "removed": [PLACE…], "checked_again": [MODULE…]}`, or the problems that refused it.
- `build`: `{"built": FILE}`, or its problems. `run` says nothing of its own when the program is built: the output is the program's.
- `test`: for each test `{"test": NAME, "description": LINE, "verdict": "ok"|"failed"|"skipped", "seed": N, "output": [LINE…]}` (`seed` only for a plain test that ran), then `{"passed": N, "failed": N, "skipped": N}`.
- `verify`: for each obligation `{"definition": NAME, "node": N, "line": TEXT}` (`line` is the line printed without `--json`), then `{"proven": N, "proven_if_they_end": N, "refuted": N, "fuzzed": N, "unknown": N, "failed_proofs": N, "accepted": BOOL}`. What stops `verify` before it starts (no solver, an option it does not know) is text on standard error.

### Writing a package

A module file may hold git's conflict markers (SPEC.md 4.3): the sides of one where a statement goes become a hole holding both, one around whole definitions reads as ours; `check` lists each conflict with both sides, `holes` lists the holes, `run`, `build` and `test` refuse the package, and an `edit` that keeps one side resolves it. Such a file is never reprinted. An `edit` reads the whole package from its text, with the change. `rename FOLDER MODULE.NAME NEW` renames a definition, or a variant, field, method or parameter named below it (`MODULE.Type.field`, `MODULE.function.parameter`): the module and each module that refers to it are printed with the new name, read back in memory, and written. `setup-git` also writes a pre-commit hook that runs `fmt --check` and `check` on each package a commit changes a module file of. `edit` writes module files (`fmt` only reprints ones that are not canonical, and `fix` writes through `edit`'s path). One runs at a time in a package: the lock is the link `.strata/edit.lock`, whose target is the id of the process that holds it; a second `edit` waits for it, and takes the lock of a process that is gone. A write puts each file whole beside its place (`NAME.strata.new`), then the journal `.strata/edit.journal` (written beside its place and renamed, so it is whole or absent), then renames each file and removes the journal. A write killed before the journal is in place changed nothing; one killed after is finished by the next command that reads the package. Ids are drawn from the package, the module and the place of each name, so two commands that read one text give the same ids. A command that only reads takes no lock: one that reads while an `edit` renames its files can see some of them new.

### Module files and git

- git merges module files as text, line by line, and shows them as text. Nothing needs setting up.
- `strata setup-git FOLDER [NEXT]` sets `NEXT merge-file` as the merge driver for the module files under FOLDER instead (`merge.strata-module.driver` in the repository's config, `*.strata merge=strata-module` in FOLDER/.gitattributes). The config is each clone's.
- `strata merge-file BASE OURS THEIRS [PATH]` merges two versions of a module file into OURS, definition by definition, matched by name (an impl by its header): a definition changed, added or removed on one side is as that side has it; the module's doc and imports are taken from the side that changed them. When a file doesn't parse, or a definition or the imports are changed on both sides in two ways, it runs `git merge-file` on the whole file, which leaves git's markers. Exit code 0 with no conflict, 1 with one, 2 when a file can't be read.
- The merge does not elaborate: after it, the next command reads the merged text again and reports what no longer checks.

### Layout

- `compiler/`: the compiler, the `strata` command. Each folder depends only on folders listed before it (SPEC.md 5.7: folders form no cycles):
  - `bytes/`: byte primitives (section 4.1), `sha256`, and the hash of definitions.
  - `syntax/`: the trees and what reads them as text: `token`, `lex` (section 1), `written` (what `parse` gives), `tree` (the stored tree, section 3), `walk` (`children`, `map_children`), `number` (node indices), `sugar` (the builders of each sugar's core form), `codec` (the stored tree as bytes, for the store), `program` (packages and problems).
  - `parse/`: the parser of section 2: `module` (`parse_module`), `cursor`, `expressions`, and its tests.
  - `storage/`: module files (section 4): `files`, `store` (the one write path), `nodes` and `node_writer` (what hashing walks), `file_layout`, `hashes`, `interim_hashes`, `renumber` (how text keeps its ids), `conflicts` (git's markers), `codec_run`.
  - `typecheck/`: names and types, from the written tree to the stored tree (sections 5 and 6): `module` (`elaborate_package`), `packages` (the steps of a package), `opening` (names and imports), `interfaces`, `bodies` (each body checked once), `expressions`, `statements`, `calls`, `operators`, `matched` and `branches` (patterns, `match`, narrowing), `coverage` (exhaustiveness), `rewritten` and `lent` (forms written out in plainer ones), `closing` (the nodes whose type only later code gives), `type_table` and `type_forms` (types as numbers in a table), `stored_types` (a type's number to its stored expression), `relations` (the solver), `meanings` (what a definition stands for), `making` (type functions), `purity`, `keeping`, `constants`, `trivial` (functions that only build a value), `whole_package`.
  - `stored/`: what the backend and the prover read off a stored program: `index`, `types`, `layout`, `identity`, `made` (types that type functions make), `numbers` (what each integer primitive lowers to), `evaluate` (constants evaluated while compiling).
  - `print/`: the printer of section 2.10: `module`, `expressions`, `settings`, `sugar_readers`, `layout`, `tokens`, `highlight`, and its tests.
  - `package/`: a package read from its folder: `loading`, `planning` (what a change to the text gives), `current` (`load_current`), `ranges`, `format` (`fmt`), `tree_store` (the store).
  - `backend/`: `module` (`build_llvm`, `run_llvm_jit`, the precompiled core and std); `lower/` (the stored tree to the mid-level IR); `mir/` (the IR and its passes in `passes`: counting (`count`, SPEC.md 10.1), `parts`, `control`, `destinations`, `under` (allocators), `mutexes`, `alike`, `shared`, `panics`; `stages`, `model`, `no_block` (`noalloc`), `advice` (`advise`), `library`, `text` (`dump --mir`)); `llvm/` (`builder`: LLVM modules through LLVM's C API, `llvm_c` its binding; `in_process`: optimised and compiled to objects inside the compiler; `jit`: ORC for `run --jit` and `repl`; `link`: the executable, with the C runtime).
  - `verification/`: the ladder of section 8: `ladder`, `proof_cache`, `proven_checks`, `certificate`, `run` (the `verify` command's options, lines and counts), `samples` (an integration test of the prover's parts); `obligation/` (the kinds of 8.1, and `walk`: a stored definition run on terms); `static/` (rung 1); `smt/` (rung 2, z3); `kernel/` (rung 3: `core` is the trusted part; `translate` the stored tree to kernel terms; `goals` its tests); `fuzz/`.
  - `foreign/`: the C header importer (`bind-c`, section 11.2) and binding packages.
  - `laws/`: laws over the whole pipeline: `module` (section 3's laws over a stored package), `elaborate` (elaborate's tests), `round_trip` and `print_round_trip` (2.11), `foreign`, `run`.
  - `command/`: one module per command, and `line` (options, loading for a command).
  - `main`: reads the command line and calls the command.
  - `known-failures.txt`: the compiler's tests that fail today, for `check.sh`.
- `tools/kernel-check.sh`: `strata verify` on `examples/laws` (every law proven) and on `examples/laws-refused` (none proven). The kernel's own goals are the compiler's test `kernel_goals`.
- `elaborate_samples/`: programs `elaborate` accepts (`accepted/`) and programs it refuses (`refused/`, each with the problem it expects on its first line); `packages/` holds packages with dependencies, accepted ones and refused cases (each case's `app` is refused with the line of its `expected.txt`).
- `runtime/runtime.c`: the C runtime. Memory is counted (SPEC.md 10.1): a block is its size, the count of the places holding it, then its words; it is freed when the count reaches 0, and there is no collector. Counts are plain words: one thread counts a block. The program's own texts have the count -1 and are never freed. A function of the runtime borrows what it is given, and its caller holds what it gives back. `STRATA_MEMORY=1` says how many blocks were left when the program ended (0, unless it exited inside), `STRATA_LEAKS=1` lists them by the routine that allocated them, `STRATA_POISON=1` fills each freed block with a word that is no value, never uses it again, and stops the program with the calls that freed it when its count is touched; `STRATA_ALLOCATIONS=1` lists the routines that allocated most.
- `runtime/tasks.c`: tasks (SPEC.md 9, 10.3 to 10.5), compiled as the end of `runtime.c`; its first comment is the C API. Green tasks on one carrier thread per core, placed once; each task has a stack with a guard page (`STRATA_TASK_STACK`, 8 MiB) and a heap of its own, given back whole when the task ends, so a cancelled or panicked task leaves nothing. A value reaches another task as a message: blocks copied by its type's routine (`strata$copy<T>`), which the receiving task's heap takes. Every wait is `park`, every wake `unpark`; locks are taken channels by address, then the run, then a carrier. `STRATA_DETERMINISTIC_SCHEDULE=N` runs every task on one carrier in an order the seed gives (`STRATA_SCHEDULE=1` prints that order as one number), `STRATA_VIRTUAL_CLOCK=1` makes time virtual, `STRATA_CARRIERS=N` sets the carriers, `STRATA_COPIES=1` (`run --copies`) reports the copies made between tasks and `STRATA_STALLS=1` (`run --stalls`) the calls that held a carrier past a time slice. On Linux the poller is epoll, woken through an eventfd, and a report's routine names come from the program file's symbol table; the C must be compiled with frame pointers (`-fno-omit-frame-pointer`), which a parked task's calls are read from. `tools/tasks-linux.sh` runs the C tests in a Linux container, arm64 and x86-64; `tools/linux-check.sh` compiles the compiler's LLVM text there and runs `check.sh` with that compiler (arm64: it checks itself, and builds and runs every example). `runtime/tests/run.sh` runs the C tests plain, under the address and thread sanitizers and under seeds; `tools/tasks-check.sh` does the same for the examples `examples/run/tasks_*`; `tools/count-operations.sh` counts the count operations a program runs; `examples/measure` holds the programs the numbers come from.
- `std/`: std's `Console`, `Files`, `Process` and `Clock` (`time`: the system's, and `virtual_clock()`) over `core.runtime`: what the LLVM backend gives `main`'s `cap` parameters.
- `core/`: the real core. `runtime.strata` is `core.runtime`: the C runtime as `extern c` declarations with contracts. Lists, dicts (a hash table of the keys' places), sets and text are written in the new language over it; `collections.strata` is the one module that keeps counts by hand (`retain`, `release`, `held_once`, `owned_of` of `core.runtime`): a list's buffer holds a count of each item, and an item is set, a list pushed to or popped, where it is when one place holds the list; the integers' operations are lowered to inline code (`compiler/stored/numbers`), and `Int` has any size: a small one is a word, a large one a block.
- `examples/run/`: programs with the output each must print (`expected.txt`), its arguments, exit code and tests' output; `check.sh` runs them.
- `examples/`: sample texts in the new language (`.strata`), from SPEC.md's own examples, each a module that parses; `grammar.strata` holds one of each form. The tests of `lex` and `parse_tests` read them.
