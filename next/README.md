# next

The rebuild of Strata (SPEC.md, planned in REBUILD.md), beside the lab. Everything here is written in the new language, as canonical text in `NAME.strata` module files (SPEC.md 2.10); the compiler builds itself.

## Build and check

- `tools/bootstrap.sh` builds the compiler with itself, to `next/target/next`. A seed `next` binary (`$NEXT_SEED`, else the worktree's last build, else `~/.cache/strata-next/seed`) builds `compiler-next` through LLVM (stage 1), stage 1 builds it again (stage 2, `next/target/next`), and the two LLVM texts must be the same bytes; when the seed is an older compiler and they differ, stage 3 must give stage 2's text. `NEXT_UPDATE_SEED=1` makes the result the shared seed. With no seed the bootstrap stops.
- **What a machine needs**: `clang` (on a Mac, the Xcode command-line tools), which compiles the LLVM text with the C runtime; `perl` (the clock of `next verify --times`); `z3` for `next verify` (`--z3 PATH`, `$STRATA_Z3`, `~/.strata/lib/strata/z3`, or one on the PATH). The lab's `strata` is needed only to make a seed from nothing.
- **A seed from nothing**: the tag `next-lab-front-end` is the last commit with the front end in the lab's language. There the lab's `strata` (0.5.8) builds that front end, which builds that commit's `compiler-next` through the lab backend; that compiler is a seed:
  ```
  git worktree add --detach /tmp/next-seed next-lab-front-end
  (cd /tmp/next-seed/next/compiler && mkdir -p target && strata build --no-verify -o target/next0)
  NEXT_CORE=/tmp/next-seed/next/core NEXT_STD=/tmp/next-seed/next/std \
    /tmp/next-seed/next/compiler/target/next0 build /tmp/next-seed/next/compiler-next -o /tmp/next1
  NEXT_SEED=/tmp/next1 next/tools/bootstrap.sh
  ```
  It is an older compiler, from before counting: its first build of the compiler needs `NEXT_BUILD_MB=8000`, and the bootstrap may take three stages. Whether it still builds today's source was last tried when the tag was made; copying a seed from a machine that has one is the sure way.
- **Owed**: the prover's modules and the tests that read the samples still reach the outside world through `core.interim`. A test's capability is a mock (SPEC.md 6.10), so they move to std's capabilities once the concrete test capabilities exist (`Files` as a real folder, a `Process` that runs z3).
- **Packages**: a package is a folder with a `strata.toml`: `[package]` gives its `name`, `[dependencies]` its path dependencies (`money = { path = "../money" }`, SPEC.md 5.1). Every command loads core, std when its folder is there, then the dependencies, each once and before the package that lists it; a package names only core, std and the packages it lists itself. `core` and `std` are every package's and are never listed; `--core` and `--std` say where they are. Git dependencies and `strata.lock` are not built.
- `tools/check.sh` is what to run before a pull request: it builds the compiler if it isn't built (`BUILD=1` builds it again), then runs `next check` on `compiler-next` and `prover` with `core` and `std`, builds each program of `examples/run` through LLVM and compares its output and exit code (then runs it again with freed blocks poisoned: the same output, and no block left at the end), runs `tools/kernel-check.sh` (the laws of `examples/laws` and `examples/laws-refused` through `next verify`), and runs `next test` on the example `tested` and on `compiler-next`. `tools/check.sh check`, `packages`, `examples`, `kernel`, `tests`, `integration` or `storage` runs one part.
- `next check|view|edit|fix|build|run|test|verify|dump FOLDER`: `--core FOLDER` (`$NEXT_CORE`, else `next/core`), `--std FOLDER` (`$NEXT_STD`, else `std` beside core), `--runtime FILE` (`$NEXT_RUNTIME`, else `next/runtime/runtime.c`). `build`, `run` and `test` go through LLVM; `--backend llvm` is accepted and changes nothing. A build's `-o` goes outside the package folder, or under its `.next`.

- **Text is the source** (SPEC.md 2.10, section 4). A module is its text file, `NAME.strata` (a folder's own module is `module.strata`), in the printer's one form; only text is committed. The compiler keeps each module's tree (ids, types, call targets, hashes, stamps) in `.strata/cache/PATH.strata` under the package folder, with the SHA-256 of the text it was read from. A command reads a module from its cache while that hash is the text's and every stamp holds; otherwise it reads the text again, keeps each id by its name in its scope, and writes the cache. Deleting `.strata/` loses only time. The lab's samples under `elaborate_samples` and `examples` are still `NAME.st` text: they are read each time and never cached.
- **Canonical files.** `next check` refuses a module file that is not what the printer writes for it, and names it; `next fix FOLDER` reprints those files; `run`, `build` and `test` reprint them before anything else. `edit` writes canonical text. A file changed by hand is fine as long as it is in that form: write it, run `next fix`, then `next check`.

- Reading the sources: they are text; search them with any text tool. `next view FOLDER MODULE.name` prints one definition (`-l 1` its interface), `next view FOLDER --split DIR` every module with what a view adds (`--types`, `--as-core`).
- The first command in a fresh clone or worktree reads every module from text and prints each to compare it with its file (about two minutes for `compiler-next`); after that only what changed is read again.
- After a merge or a pull, the next command reads again each module whose text changed and each module with a stamp that no longer holds (it used a definition whose interface changed), and reports what no longer checks.

## Tests

A `test` takes capabilities as `cap` parameters and gets a do-nothing mock for each (SPEC.md 6.10); `mock T` makes one in a body. An `integration test` gets the real ones: the files of the folder it runs in, the console, the process. `next test FOLDER [FILTER]` runs the plain tests; `--integration` runs both kinds. `check.sh tests` runs the plain tests, `check.sh integration` both. A plain test's tasks run on one carrier, in an order a seed gives (SPEC.md 9.7): the run draws a number, the test at position P gets that number plus P, and a failed test's output ends with its seed. `--seed N` gives every plain test the seed N, which replays that order. An integration test's tasks run as a program's do.

## `--json`

Every command takes `--json`: what it says goes to standard output as JSON objects, one a line. The exit code is the same with or without it. A mistake in the command line itself (exit 2) is text on standard error.

- A problem, from any command: `{"file": F, "line": N, "column": N, "message": M}`, or `{"message": M}` when it has no place.
- `check`: `{"package": NAME, "modules": N, "cached": N, "checked_again": N}`, or its problems.
- `view`: one object for each definition, `{"module": M, "name": NAME, "kind": K, "public": BOOL}`, with `"text": TEXT` at level 1 and 2. `kind` is `fn`, `type`, `trait`, `impl`, `let`, `law`, `test`, `extern` or `conflict`.
- `holes`: for each hole `{"module": M, "definition": NAME, "hole": NAME, "choices": N, "goal": TYPE, "scope": [{"name": NAME, "type": TYPE}…], "interface": TEXT}` (`hole` is empty and `choices` is the number of sides for a merge conflict).
- `doc`: for a module `{"module": M, "doc": [LINE…]}`, then for each public definition `{"module": M, "name": NAME, "kind": K, "public": BOOL, "doc": [LINE…], "interface": TEXT}`; for one definition the same object with `"laws": [{"module": M, "name": NAME, "text": TEXT}…]` and `"tests": […]`, those that mention it.
- `edit`: `{"written": [FILE…], "removed": [PLACE…], "checked_again": [MODULE…]}`, or the problems that refused it.
- `build`: `{"built": FILE}`, or its problems. `run` says nothing of its own when the program is built: the output is the program's.
- `test`: for each test `{"test": NAME, "description": LINE, "verdict": "ok"|"failed"|"skipped", "seed": N, "output": [LINE…]}` (`seed` only for a plain test that ran), then `{"passed": N, "failed": N, "skipped": N}`.
- `verify`: for each obligation `{"definition": NAME, "node": N, "line": TEXT}` (`line` is the line printed without `--json`), then `{"proven": N, "proven_if_they_end": N, "refuted": N, "fuzzed": N, "unknown": N, "failed_proofs": N, "accepted": BOOL}`. What stops `verify` before it starts (no solver, an option it does not know) is text on standard error.

## Writing a package

An `edit` of one module reads only that module and the ones it refers to when no interface of the module changes and no other module's check relied on a body that does (`.strata/cache/body-uses` lists those uses: the unfolds and `comptime` evaluations); any other edit reads the whole package. `edit` writes module files (`fix`, `run`, `build` and `test` only reprint ones that are not canonical). One runs at a time in a package: the lock is the link `.strata/edit.lock`, whose target is the id of the process that holds it; a second `edit` waits for it, and takes the lock of a process that is gone. A write puts each file whole beside its place (`NAME.strata.new`), then the journal `.strata/edit.journal` (written beside its place and renamed, so it is whole or absent), then renames each file and removes the journal. A write killed before the journal is in place changed nothing; one killed after is finished by the next command that reads the package. Cache files are written after the text, each whole beside its place and renamed; a write killed between leaves a cache that is not of its text, which the next command reads again. Ids are drawn from the package, the module and the place of each name, so two commands that read one text write the same cache. A command that only reads takes no lock: one that reads while an `edit` renames its files can see some of them new.

## Module files and git

- git merges module files as text, line by line, and shows them as text. Nothing needs setting up.
- `next setup-git FOLDER [NEXT]` sets `NEXT merge-file` as the merge driver for the module files under FOLDER instead (`merge.strata-module.driver` in the repository's config, `*.strata merge=strata-module` in FOLDER/.gitattributes). The config is each clone's.
- `next merge-file BASE OURS THEIRS [PATH]` merges two versions of a module file into OURS, definition by definition, matched by name (an impl by its header): a definition changed, added or removed on one side is as that side has it; the module's doc and imports are taken from the side that changed them. When a file doesn't parse, or a definition or the imports are changed on both sides in two ways, it runs `git merge-file` on the whole file, which leaves git's markers. Exit code 0 with no conflict, 1 with one, 2 when a file can't be read.
- Not built: the lexer reading git's conflict markers as tokens (SPEC.md 4.9), so a file with markers does not parse, and `check`, `build` and `holes` report the first marker as a syntax error.
- The merge does not elaborate: after it, the next command reads the merged text again and reports what no longer checks.

## Layout

- `compiler-next/`: the compiler, the `next` command. Its modules:
  - `tree`: the stored tree of SPEC.md section 3.
  - `token`: the lexer's tokens (section 1).
  - `written`: the tree as written, which `parse` gives and `elaborate` turns into the stored tree.
  - `lex`: the lexer of section 1 (`lex`, `render`, `line_column`), its laws and their tests.
  - `parse`: the parser of section 2 (`parse_module`, `parse_expression`), with `parse_cursor` (the place in the tokens, comments set aside) and `parse_expressions` (expressions, types, patterns and statements: they call each other, so they are one module).
  - `sugar`: one builder per sugar form, giving its core form, and the readers that are their inverses.
  - `parse_tests`: the parser's tests.
  - `elaborate`: names and types, from the written tree to the stored tree (sections 5 and 6): `elaborate_package(written, dependencies)`, and `elaborate_with_core`. Its parts:
    - `walk`: the stored tree's nodes, `children` and `map_children` (section 3.1); `number`: node indices through them.
    - `world`: the types elaboration computes with and what each key names; `read`: stored modules read into it; `builtin_keys`: core's keys, looked up by name once.
    - `types`: unification with the occurs check, subtyping, the stored expression of a type; `patterns`: exhaustiveness, in one place.
    - `state`: a module's names (section 5.3), the tables it fills, node making; `infer`: expressions, statements, patterns and types; `declare`: definitions, interfaces first and bodies after; `settle`: types and deferred targets put into the tree.
    - `laws`: the laws of section 3 as checks of a stored package; `purity`: the pure functions, over the stored calls; `dump`: a stored definition as lines; `elaborate_tests`: the tests.
  - `files`: a package folder read as modules' texts, through std's `Files`.
  - Module files and the commands that read and write them:
    - `store`: a package's files: each module's text in `NAME.strata` and its tree in a cache file under `.strata/cache/` with the SHA-256 of that text (SPEC.md section 4), the samples' `NAME.st`; and the one write path for text (14.3): every file whole beside its place, a journal, then the renames. `text_hash`: that SHA-256, in machine words.
    - `renumber`: how text keeps its ids (3.1): each id found by its name within its scope (`Shape.Circle.radius`, `impl Add for Money.add`), a new name's id drawn from its module and its place, ids changed through a module.
    - `loading`: a package from its files read (cached modules as their caches hold them, text modules elaborated among them, ids settled), each definition's dependencies and stamp (4.7), whether stored stamps hold.
    - `planning`: what a change to a package's text gives: the changed modules read from text and elaborated in memory among the cached ones, their users read again when a stamp no longer holds, each changed module's canonical text. `current`: a package as its text is now (`load_current`): stale modules read again, caches written, non-canonical files named or reprinted.
    - `command_edit`: `next edit FOLDER MODULE < text` and `--rm NAME`: the change planned, each changed module's canonical text written only if it checks. `command_fix`: `next fix FOLDER`.
    - `command_view`: `next view FOLDER [SELECTOR] [-l 0|1|2] [-k KINDS]`: the package's map, a module as the text `edit` reads back, a definition, a member or a method.
    - `command_check`: `next check FOLDER [--full]`: the package read as its text is now; a file out of canonical form is a problem; `--full` reads every module again and compares it with its cache.
    - `command_laws`: the laws of these commands, stated, and run over small packages.
  - `main`: the `next` command: `next check DIR`, `next build DIR -o EXE`, `next run DIR -- ARGS`, `next view`, `next edit`, `next fix`, `next dump DIR -o OUT`, `next test DIR [FILTER]` (each test of the package run in a program of its own run: its name, the first line of its description, `ok` or `failed`; exit 1 when one failed). It reads core (`--core`, `$NEXT_CORE`, else `next/core`), then std when its folder is there (`--std`, `$NEXT_STD`, else `std` beside core), then the package.
  - The printer of section 2.10: `print_scope` (settings, the names in scope), `sugar_readers` (each sugar read back from its core form), `layout` (documents and line breaking), `print_expressions`, `print` (`print_module`, `print_definition`); `print_tests`, and `print_round_trip` (the round-trip laws over core, std, the samples, the kernel, the prover and the compiler).
  - The binary format of section 4:
    - `bytes`: the primitives of 4.1, a writer and a reader each, with the laws that reading gives back what a buffer holds.
    - `sha256`: SHA-256 in whole-number arithmetic.
    - `nodes`: what the format reads off a node of `walk`: its children with each body left out, a definition's bodies, its ids, keys and type.
    - `node_writer`: one node's tag, flags and fields (4.4, 4.6), as stored or in the hashed form of 4.7.
    - `file_layout`: what the writer, the reader and the hashes all compute from a module: the id table, the keys of other modules, the type lists, each definition's texts.
    - `hashes`: the interface hash, the code hash, the text hash, stamps (4.7).
    - `encode`: `encode_module`, a module's file (4.2 to 4.5).
    - `decode`: `decode_file`, `decode_module` and `read_header` (the table of contents alone): total on any bytes (4.10).
    - `evidence`: the proof cache and the certificate (4.8), their layout.
    - `samples`: stored modules made from a seed, of every node form.
    - `binary_laws`: the laws of 4.11, stated, and run over generated modules, changed bytes and cut files; `binary_corpus` runs them over core and the accepted samples, elaborated.
  - The L0 backend:
    - `mir`: the mid-level IR (routines of blocks of typed values, each value and slot plain or counted; `well_formed`, which also checks that every routine's counts balance along every path of its blocks; its laws); `mir_builder`: one routine built a block at a time.
    - `count`: counting (SPEC.md 10.1), a pass over the IR. Lowering says the kind of each value and which stores take a place's old value; the pass adds `Dup`, `Drop` and the taking of a slot's word: slots hold, values are lent, a call's result is held by the caller, arguments are lent, a slot is let go of at the end of the last block that can reach a read of it, and every drop of a block comes last in it. Its laws are stated first.
    - `lower`: the stored tree to the IR, with the kind of each type's values, a release routine for each type held in a block (`strata$release<T>`: one holder fewer, and at the last one each counted word of the block released and the block freed; a lambda's block names its own), and a routine that makes a value held once before a field of it is changed where it is (`strata$unique<T>`); beside it with `lower_index` (what keys name, tags, impls), `lower_layout` (node indices of interfaces and bodies), `lower_types` (types put in, record fields, tags, type arguments) and `lower_numbers` (the integers' primitives as runtime calls).
    - `llvm_text`: LLVM IR as text from the IR; `link`: `clang` with the C runtime; `backend`: `build_llvm`, all of it end to end.
  - `GAPS.md`: the tests that fail and why; `known-failures.txt` names them for `check.sh`.
- Verification's rungs 1 and 2 (SPEC.md section 8), in `compiler-next`: `next verify FOLDER [SELECTOR] [--rung static|z3|kernel] [--require proven] [--assumed] [--times] [--scripts]`. `PROVER_GAPS.md` lists what the compiler refused on the way.
  - `smt_terms`: SMT terms hash-consed in a store, each with a structural hash, printed once as SMT-LIB 2.
  - `solver`: one z3 process a query, under a budget of resource units; its answer read, never guessed.
  - `verdict`: the verdicts, the kernel's too, and the one function from a solver's answer to a verdict.
  - `facts`: facts named by origin and term hash, with the origin's stamp; obligations.
  - `proof_cache`: `strata.proofs`, its layout, and what it gives for an obligation: the kept verdict, a core to ask again, or nothing.
  - `static_rung`: rung 1, one pass over formulas (ranges, nonzero, differences, lengths, Booleans, variants, one or two linear facts); `static_terms` reads terms as its formulas.
  - `ladder`: one obligation through the cache, rung 1 and rung 2.
  - `logic_sorts`: what the logic means for each type: its sort, a datatype for each record, sum and tuple.
  - `obligation_walk`: a stored definition run on terms: every obligation of section 8.1 at its node, facts by origin, callees by their contracts, a body read only when it ends plainly, loops by their invariants, structural and measured recursion.
  - `obligations`: the kinds of section 8.1, the vacuity checks; `verify`: options, lines and counts; `verify_command`: the command; `prover_samples`: each part on sample terms beside z3; `interim_hashes`: stand-ins until the backend builds `hashes`.
- The kernel, rung 3 of the verification ladder (SPEC.md section 8.5), is in `compiler-next/`:
  - `kernel_core`: the trusted part. Terms, `infer`, `check`, `weak_head`, `convertible`, inductive types with recursors, the built-in equality, integers and integer axioms, `define`, `declare`, `add_inductives`, `admit` (a constant on an oracle's word) and `prove`, whose theorem names the oracles it rests on.
  - Untrusted, checked by it: `kernel_names` (terms written with names, the library's name table), `kernel_library` (connectives, equality's lemmas, natural numbers, lists, `Bool`), `kernel_rewrite` (normal forms and rewriting), `kernel_steps` (the proof steps of section 8.4 and `proven`), `linear_arithmetic` (the `arithmetic` procedure), `kernel_integers` (its lemmas), `kernel_goals` (the kernel's own goals, as a function a `test` asserts).
  - `kernel_translate`: the translation from the stored tree. Type definitions become inductive types, functions definitions through recursors, laws statements, written proofs steps; a bound becomes one binder per method of its trait and one hypothesis per law. Types that hold each other are made as one group, a `List` or `Option` of one of them as a member of the group; a loop that pushes one value an item is read as a map; a record update as a match on the record. `prove_by_kernel(packages, key)` and `prove_with(translator, key)` give a `KernelVerdict`.
- `kernel-check/GAPS.md`: what the new compiler and the kernel lacked on the way.
- `tools/kernel-check.sh`: `next verify` on `examples/laws` (every law proven) and on `examples/laws-refused` (none proven). The kernel's own goals are the compiler's test `kernel_goals`.
- `elaborate_samples/`: programs `elaborate` accepts (`accepted/`) and programs it refuses (`refused/`, each with the problem it expects on its first line); `packages/` holds packages with dependencies, accepted ones and refused cases (each case's `app` is refused with the line of its `expected.txt`).
- `runtime/runtime.c`: the C runtime. Memory is counted (SPEC.md 10.1): a block is its size, the count of the places holding it, then its words; it is freed when the count reaches 0, and there is no collector. Counts are plain words: one thread counts a block. The program's own texts have the count -1 and are never freed. A function of the runtime borrows what it is given, and its caller holds what it gives back. `STRATA_MEMORY=1` says how many blocks were left when the program ended (0, unless it exited inside), `STRATA_LEAKS=1` lists them by the routine that allocated them, `STRATA_POISON=1` fills each freed block with a word that is no value, never uses it again, and stops the program with the calls that freed it when its count is touched; `STRATA_ALLOCATIONS=1` lists the routines that allocated most.
- `runtime/tasks.c`: tasks (SPEC.md 9, 10.3 to 10.5), compiled as the end of `runtime.c`; its first comment is the C API. Green tasks on one carrier thread per core, placed once; each task has a stack with a guard page (`STRATA_TASK_STACK`, 8 MiB) and a heap of its own, given back whole when the task ends, so a cancelled or panicked task leaves nothing. A value reaches another task as a message: blocks copied by its type's routine (`strata$copy<T>`), which the receiving task's heap takes. Every wait is `park`, every wake `unpark`; locks are taken channels by address, then the run, then a carrier. `STRATA_SEED=N` runs every task on one carrier in an order the seed gives (`STRATA_SCHEDULE=1` prints that order as one number), `STRATA_VIRTUAL_CLOCK=1` makes time virtual, `STRATA_CARRIERS=N` sets the carriers, `STRATA_COPIES=1` (`run --copies`) reports the copies made between tasks and `STRATA_STALLS=1` (`run --stalls`) the calls that held a carrier past a time slice. On Linux the poller is epoll, woken through an eventfd, and a report's routine names come from the program file's symbol table; the C must be compiled with frame pointers (`-fno-omit-frame-pointer`), which a parked task's calls are read from. `tools/tasks-linux.sh` runs the C tests in a Linux container, arm64 and x86-64; no compiled Strata program has run on Linux yet. `runtime/tests/run.sh` runs the C tests plain, under the address and thread sanitizers and under seeds; `tools/tasks-check.sh` does the same for the examples `examples/run/tasks_*`; `tools/count-operations.sh` counts the count operations a program runs; `examples/measure` holds the programs the numbers come from.
- `std/`: std's `Console`, `Files`, `Process` and `Clock` (`time`: the system's, and `virtual_clock()`) over `core.runtime`: what the LLVM backend gives `main`'s `cap` parameters.
- `core/`: the real core. `runtime.st` is `core.runtime`: the C runtime as `extern c` declarations with contracts. Lists, dicts (a hash table of the keys' places), sets and text are written in the new language over it; `collections.st` is the one module that keeps counts by hand (`retain`, `release`, `held_once`, `owned_of` of `core.runtime`): a list's buffer holds a count of each item, and an item is set, a list pushed to or popped, where it is when one place holds the list; the integers' operations are lowered to runtime calls, and `Int` has any size.
- `examples/run/`: programs with the output each must print (`expected.txt`), its arguments, exit code and tests' output; `check.sh` runs them.
- `examples/`: sample texts in the new language (`.st`), from SPEC.md's own examples, each a module that parses; `grammar.st` holds one of each form. The tests of `lex` and `parse_tests` read them.
