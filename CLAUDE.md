# Working on Strata

Where things are tracked:
- [BUGS.md](BUGS.md): bugs to fix. A PR that fixes one removes its entry.
- [ISSUES.md](ISSUES.md): larger design problems.
- [SPEC.md](SPEC.md): the language the rebuild implements.
- [REBUILD.md](REBUILD.md): the plan for rebuilding it: scope, rules, layers, and how the decisions were reached.
- [IDEAS.md](IDEAS.md): ideas for possible future changes, nothing else.
- The README and `docs/` describe what is built.

## Comments and docs

- A comment never states a fact about the code ("this holds for all X", "every caller does Y", "we guarantee Z"). Write it as a contract, invariant, law or lemma, where it is checked.
- Doc comments: a line or a few on each module, type and function, saying what it is for. Elsewhere, a comment only to name or sketch an algorithm; prefer naming the function after it.
- If a comment explains what something is, rename the thing instead.

## Writing code

- Specification first: types, signatures with contracts, laws and invariants, with `?hole` bodies; `strata check` until they fit; then fill each hole (`strata holes` gives its goal and context; a smaller model can fill one) and `verify`.
- Prove instead of testing: properties as contracts, laws and lemmas proven by `verify`; tests only for what touches the outside world.

Strata is written in Strata: the `strata` command is the `compiler/` package, built by a `strata` before it. The previous implementation (the lab) was removed after L7 (tag `last-lab`); its std is kept as text in `old/std/` for porting. There is no Rust (tag `last-rust`).

## Conventions

- Commit each step (the user wants every change tracked) and push to `origin main` (github.com/anonx3247/strata), through a PR from a branch in its own worktree.
- Build: `tools/bootstrap.sh` builds `target/strata` with itself (a fixed point: the seed builds stage 1, stage 1 builds stage 2, and their LLVM texts must be the same bytes, else stage 3 must give stage 2's). The seed is `$STRATA_SEED`, else the worktree's last build, else `~/.cache/strata-next/seed`. It needs clang (Xcode command-line tools) and Homebrew's `llvm` (`opt`, `llc`). While iterating, build one stage: `target/strata build compiler --core core --std std --runtime runtime/runtime.c -o OUT`. A PR needs one stage plus the `tools/check.sh` parts for what it changes; run the full bootstrap for changes to the backend, the runtime or core, and before a release.
- Commands take `--core`, `--std`, `--runtime`; by default `$STRATA_CORE`, `$STRATA_STD`, `$STRATA_RUNTIME`, else under `$STRATA_HOME` (an installed release's `lib/strata`), else `core`, `std` beside core and `runtime/runtime.c` from the current folder (the repository's root).
- There is no CI (user's call): before every push, run the `tools/check.sh` parts for what you changed (`check`, `packages`, `examples`, `kernel`, `tests`, `integration`, `storage`, …; README.md "Build and check") and `strata verify` the functions you changed by name.
- A PR that changes proven code commits the refreshed strata.proofs (`tools/refresh-proofs.sh PACKAGE MODULE...`; SPEC.md 8.7, README "Build and check").
- Module files are canonical text: `strata fmt FOLDER` reprints them, `strata fmt FOLDER --check` refuses one that isn't (check.sh runs it on core, std and compiler). A change to the printer comes with its reprint.
- Merging branches: `strata setup-git` makes git merge module files definition by definition (`strata merge-file`); after a merge, diff each touched file against origin/main and run `tools/check.sh check`.
- Releases: `tools/release.sh` assembles `target/release-dist/strata-macos-arm64.tar.gz` (the compiler from `target/strata`, core, std, the runtime's source, z3); `tools/release-check.sh` checks it unpacked in a fresh folder with a fresh HOME. `site/install.sh` installs the latest GitHub release.
- Layout: `compiler/` (the `strata` command), `core/`, `std/`, `runtime/` (the C runtime: `runtime.c`, `tasks.c`; no new C functions), `examples/` (programs `check.sh` builds and runs, laws, samples), `elaborate_samples/`, `kernel-check/`, `tools/`, `old/std/` (the lab's std as text), `docs/`, `site/` and `editors/` (the tree-sitter grammar, Helix and VS Code).
- Verify UI changes (the site) with headless Chrome screenshots: `"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --disable-gpu --hide-scrollbars --window-size=1700,1000 --virtual-time-budget=4000 --screenshot=out.png "http://127.0.0.1:PORT/"`; serve `site/` with `python3 -m http.server PORT` in the background, and kill **only that port** afterwards (`kill $(lsof -ti tcp:PORT)`).
- Run long commands under a time limit (macOS has no `timeout`: `perl -e 'alarm N; exec @ARGV' cmd`), and BSD `sed`.
