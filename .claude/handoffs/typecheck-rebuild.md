# Type checker rebuild: handoff

PR #1840 (draft, branch `typecheck-rebuild` in the worktree `strata-typecheck`, base `c-compiler` #1837). The agent never merges it.

## State
- `compiler/typecheck/` is the checker; `compiler/elaborate/` is deleted. The printer keeps the few old parts it reads in `print/{world,read,types}`.
- Built by the old checker on the same main: `target/main` (source in `target/main-src`, origin/main plus c-compiler, patched forward with `git diff OLD NEW -- compiler core std runtime`). `target/next` is the new compiler built by `target/main`.
- Scripts that survive a restart: `target/cmp/` (`cmpdump.py OLD NEW`: definitions by module and id, `flats`, `types` tables and places left out, names compared as sets; `dump.sh PACKAGE`). The session scratchpad gets emptied by restarts.

## Compared with the old checker (same main, 2026-12-21)
- core 2204 of 2209 definitions the same; std's own all the same; the compiler 12454 of 12460 (the 6th is difference 4 below, in `kernel.translate.step_way`).
- Samples: accepted 41 of 42 (`narrowed_by_part`, new: the old one is wrong), refused 208 of 209 (`structural_names_of_one_id`: the old reports one problem twice), with_std 9/9, packages 25/25, examples 250/250.
- The 5 core differences: `self.live()` in a contract's own `requires` keeps its type's `where it >= 0` (the old dropped it there alone).

## Ported from main since the first merge
5cdaee35b (`mut xs[i].a.f()` lends the element), 0a44d63d0 (`text = text + s` appends), 4d20572dd (purity worklists; our demand-driven search kept), a680857a4 (keys and the value worked out once, before the item is taken out; a call that reads what it was lent is refused) decided from the written form with no second check (`typecheck/lent.strata` `changes_key`, `rewritten.some_part`), f20c88a17 (`mut d.entry(key, or: value)`), fd46d7e17 (the old checker's node count for a literal's late type; the new one had it right already).

## Behaviour differences, each judged
1. `self.live()` above.
2. One report where the old gave two (`structural_names_of_one_id`).
3. `xs.fold(start: 0, combine: (sum, x) -> …)` and `[19, 21].filter(…)` into `[]u8`: old internal failure (fixed on main too by fd46d7e17), new fine.
4. A pattern that takes some values of a member (`Some(Red)`) no longer removes the member when it fails (SPEC.md 6.5 now says so; sample `narrowed_by_part`). The old checker narrowed `c` to `None` after `if c is Some(Red) { return }`.

## Performance (instructions, `STRATA_SPENT=1 STRATA_CARRIERS=1 STRATA_STORE=off`, check)
Same main (8197eed93), G: core 5.83 -> 1.27, std 3.62 -> 0.74, compiler 42.84 -> 17.23, per line 234K -> 56K (parse 51K). Generated programs: `target/cmp/w`, script `target/cmp/measure.sh`. Left: text names compared in `find_local` (C interns names in the lexer), boxed `Expression` trees with types as trees (the optimizer session moves `Expression.type_` to a type id after this PR: keep the id to Expression conversion in `stored_types` and `state.node_type`), count changes on every shared list.

## Checks done (2026-12-21)
fmt --check; stages 2 and 3 give the same LLVM text; check.sh `check`, `tests` ok; `packages` fails on arc_never_given and arc_argument_kept_by_none, the LLVM binding on `global_cell`: all three the same with the old checker on main; `examples` 192 ok, `items_read_while_changed` fixed after (binds first); laws verified by name: none refuted.

## Next
The coordinator merges #1837, then this. The optimizer session moves `Expression.type_` to a type id on top of it.
