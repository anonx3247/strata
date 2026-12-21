# The strata command

`strata COMMAND FOLDER [options]`: each command takes a package folder (one holding a `strata.toml`). `strata --help` lists the commands, and `strata COMMAND --help` prints one command's arguments and options; a mistake prints that usage on standard error and exits with 2. `--json` gives one JSON object per line. Exit codes: 0, 1 for problems found, 2 for a mistake in the command.

core and std are found through `--core`/`--std`, else the package's `strata.toml` (`core = "PATH"` and `std = "PATH"` in `[package]`, relative to the package: the compiler's own sets `../core` and `../std`), else `$STRATA_CORE`/`$STRATA_STD`, else `$STRATA_HOME/core` (the release sets `STRATA_HOME`).

## Checking and running

- `check FOLDER`: parse and type-check; each problem as `path:line:column: message`.
- `run FOLDER -- ARGS`: build, then run. `--copies` reports each copy made between tasks, `--stalls` each call that held its carrier past a time slice.
- `build FOLDER -o EXE`: an executable through LLVM and the runtime, with its LLVM text beside it (`EXE.ll`). It keeps every run-time check not proven in `strata.proofs` (`--no-verify`: all of them). `--release` verifies first, links the program whole and drops what nothing reaches; an unused member of a sum is an error there. `--certify` (with `--release`) writes `EXE.certificate`. `--check-invariants` checks unproven loop invariants at run time. `--unchecked` (or `checks = "none"` in `[package]`) leaves out every run-time check, proven or not: machine integers wrap, an index out of range is not caught.
- `check-certificate FOLDER NAME.certificate`: build again, compare with the certificate, replay each proof.
- `test FOLDER [FILTER]`: run the `test` blocks whose names hold FILTER, with do-nothing mock capabilities. `--integration` also runs integration tests with the real ones; `--seed N` fixes the order of a test's tasks, so a failure replays; `--skip NAME`.
- `verify FOLDER [SELECTOR]`: prove the obligations ([verification.md](verification.md)).

## Reading and changing code

- `view FOLDER [SELECTOR]`: the package's map, a module or a definition; `-l 0|1|2` for names, interfaces or everything; `-k fn,type,…` for kinds; `--split DIR` writes each module as a file.
- `doc FOLDER [SELECTOR]`: a module's doc and its public definitions' docs and interfaces; a definition's, with the laws and tests that mention it.
- `holes FOLDER [SELECTOR]`: each `?name` hole with its goal, the names in scope with their types, and its definition's interface.
- `edit FOLDER MODULE`: the text piped in replaces or adds definitions by name; `--rm NAME` removes one. The module is written only when the result checks.
- `c FILE -o EXE`: a C file compiled straight to LLVM IR, with no mid-level IR, then through the LLVM passes and code generation of a dev build; clang preprocesses and links. It is there to measure what compiling Strata costs beyond compiling C. `--times` says how many instructions each step took. Left out: wide character literals, variable-length arrays, `const` in `_Generic`, and calls that pass a struct by value to a function of another file. For `build`, `$STRATA_SPENT` writes the instructions retired by the end of each phase; with `$STRATA_CARRIERS=1` the phases do not overlap.
- `rename FOLDER MODULE.NAME NEW`: rename a definition and every use; its id stays, so nothing is checked again.
- `advise FOLDER [WORDS]`: where the package's routines copy a value or hold it twice where they need not, and where an arena copies out a block of its value (SPEC.md 10.3), read off the counts of its lowered program: each finding's place, cause, fix and estimated cost (its weight, a copy on write or an arena copy 64 and a second holder 1, times 10 for each loop around it), the costliest first. An arena copy's place is the arena's line, and its cause one of: the value holds an input or a part of one (fix: build it inside the arena), it is the result of a call through a value (fix: call the routine by name), or a block the C runtime or a routine with hand-written counts made. `examples/advise/arena_copies` shows the first two. `--top N` keeps the first N, `--all` adds core's and std's routines, `--json` prints one object a finding. It lowers the whole program, so it takes about as long as a build's front half (17 s on `compiler`).
- `fmt FOLDER [--check]`: reprint modules not in canonical form.
- `fix FOLDER`: write each function that only builds a value as its literal; `--invariants` searches loops for invariants that prove more and writes them.

## Git and C

- `setup-git FOLDER`: make git merge module files definition by definition, through `merge-file O A B`.
- `bind-c HEADER [-o FILE]`: the binding module of a C header (`extern c` declarations, handle types, constants), read through `clang -E -C`; `--library NAME` names the library.

## Debugging the compiler

- `dump FOLDER -o OUT`: the stored packages as text.
- `dump FOLDER [WORDS] --mir [--after PASS]`: the mid-level IR after a pass.
