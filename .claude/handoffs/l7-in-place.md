# L7: values in place in the dev profile (handoff, 2026-12-10)

Branch next-in-place (worktree .claude/worktrees/in-place), on origin/main a6205182. Draft PR, not for merge: it loses.

## What was measured first
- Cost of one `Some` box: microbenchmark (20 M calls of `fn find(i: s64) -> s64?`, 17 M `Some`) 6.41 G instructions with the box vs 0.567 G with the same result as an in-place record `{present: Bool, value: s64}`: about 340 instructions per box (allocate, tag, free). The ceiling is real: 204 M two-word blocks in a compiler-next build (l7-list-header.md).
- Sample of a compiler-next build by main's compiler: about 30 % of busy samples in strata_allocate/free/memset, 52 % with dup/drop.

## What was built (one step: Some in place)
- `Wrapper.InPair`: `Some` of one plain word (not wide, not a sum of atoms) is an aggregate {tag, payload}; `None` is {tag, 0}. `pair_option` / `pair_of_plain` / `pair_payload`, `machine_type` and `own_size_kind` give 2 words, `wrap`/`unwrap`/`tag_of`/`head_word` (atom patterns), `atom_of` (atoms, zero values), a word constant met where a pair is expected becomes {word, 0} (lower_expression; builder `finish` for writes to aggregate slots, `with_slot_words`).
- Held by a generic type, tuple, function, sum or C (note_several_words -> note_tagged): the payload goes to `confused`/`boxed`, so that option is a block everywhere in the program, as inline records already are.
- Microbenchmark with it: 6.41 G -> 0.593 G instructions (10.8x). Stage 2 builds compiler-next with NEXT_CHECK_MIR=1.

## Result on compiler-next (cold builds, 3 alternated, main's compiler vs the branch's)
- instructions 348.9 G -> 354.8 G (+1.6 %) after two speed fixes (first try +4.9 %: pair_option normalising types twice on every expression); `check` alone -0.5 %; peak RSS within noise (1.6-2.3 GB, machine loaded).
- Almost nothing stays in place: the .ll has 50 functions returning [2 x i64] vs 48 on main; get<s64> does, get<Id> and the other hot ones are boxed because some list/dict/closure/sum of the program holds their option. The classification costs more than the few boxes saved.

## Conclusion / next
Boxing wherever a generic holds the value kills the win, for options as for lists (#1238). The win needs generic holders to keep the 2-word layout: core/collections lists (and Dict entries) with an item stride per instance (an intrinsic `item_words[T]`, loads/stores of an aggregate at index * stride + HEADER_WORDS; `shared_class` adds the stride to its class), closures and sums holding a pair. That is the next step; only then re-measure. Also worth taking separately: the 340-instruction cost of one small box (allocate + strata$tag + free) itself.

## Step 2 (2026-12-10, same branch, rebased on b8be6e80): list items at their width
Built (commit on next-in-place):
- core/collections: primitives `item_words[T](buffer)`, `item_load[T](buffer, index)`, `item_store[T](buffer, index, value)`; every []T method (item, push, pop, put, with_item, get, last, insert, remove, reversed, slice, copied, grown, table_of) uses them; buffers allocate `room * item_words + HEADER_WORDS`, copy `count * item_words` words. Dict/Set hold lists, so they follow.
- backend: `item_words_of` (2 for a `pair_option`, else 1), `lower_item` (Load/Store Whole at buffer + 16 + index * words * 8), list literal stride, `note_parts` (a List/Dict/Set holding a pair option no longer boxes it), `counting_class` adds the width (`2w`) so shared bodies are one per width class, `paired_operands` (a word operand such as `None` of eq/ne/cmp on a pair option becomes {word, 0}: fixed collections' MIR misfit in Dict.contains).
- Bootstrap: core gains primitives the seed doesn't know, so stage 1 = seed with ORIGIN/MAIN's core (git archive origin/main next/core to a temp dir), stage 2 = stage 1 with the branch's core. Script used: scratchpad inplace-build.sh.
Findings:
- item_store's value argument is taken by the call (the counting pass retains a parameter passed to it): a manual `retain` before it leaked one count per push (counting example 3072 blocks, a 100-push test 100 blocks). Removed the retains in push/put/with_item; the test then leaves 0 blocks. pop's held branch: `taken := item_load; result := Some(taken); release(taken)`.
- Debug builds (report in note_parts / note_tagged) showed NO pair option of compiler-next is noted as held anywhere after this change, yet only 26 functions return [2 x i64] (mostly records): few compiler options have a plain one-word payload (counted payloads were already pointers). The win may be small on compiler-next; measure.
- Examples after step 2 before the retain fix: 7 FAIL of 33 run (arena_size, capabilities, counted_words, counting, fields_in_place: leaks; collections: MIR misfit, fixed; c_structs: the built compiler itself faults in strata_allocate while building that example, i.e. a miscompile in the stage-2 compiler, probably c_struct#141 returning [2 x i64]). extern_requires took 2341 s (machine loaded).
Next: rebuild stage 2, rerun examples (check leaks gone), chase c_structs (does stage 1 build it fine? then diff stage 2's c_struct lowering), measure instructions/peak RSS vs main (seed vs stage 2 building compiler-next, alternated, /usr/bin/time -l), then closures/sums holding the pair, then PR. PR #1245 (printer Owned lent fix) is separate.
Measured (2026-12-10, after the retain fix and paired_operands; stage 2 vs the seed = main, both building the branch's compiler-next cold, 3 alternated, /usr/bin/time -l): instructions median 329.54 G (main) -> 330.98 G (branch), +0.44 %; peak footprint 2.259 GB -> 2.242 GB (-0.8 %, within noise); wall about the same. Still a small loss: lists in place cost item_words multiplies and wider copies, and few compiler options are pair options. Examples not rerun after the fixes yet; c_structs fault not chased yet.

## Step 3 (2026-12-11): finished for merge (user's decision)
- c_structs: stage 2 faulted because `CStruct?` (a one-word inline record holding a list) was a pair with an uncounted payload. `pair_payload` now requires `counted_held == 0`.
- Functions/closures hold the pair: `note_parts` treats a FunctionType like a list (no boxing), `lower_lambda` types its parameters by `machine_type`. Tuples and sums still box it.
- Elaborate: `collections.item_store` counts as keeping its arguments, as `runtime.retain` does (owned_lent_to_keeper).
- Rebase had dropped #1245's print/expressions change; restored from main.
- Examples 111/111, fixed point holds (seeded by the branch's own stage 2), full check.sh passes.
- Measured (branch binary vs shared seed = main 81678cde, both building main's compiler-next cold, 3 alternated, medians): instructions 328.07 G -> 330.28 G (+0.7 %), peak footprint 2.270 GB -> 2.188 GB (-3.6 %), wall 9.82 s both.
- Separate main bug (not this branch): a lambda argument to a generic whose body is `if … { Some(s) } else { None }` gives "internal: `main` was given N node indices and has N+2 nodes" (repro: scratchpad inplace-bug.strata.txt, also with the seed).
