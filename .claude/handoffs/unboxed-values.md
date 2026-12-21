# Unboxed values: where things stand (read this first; older notes follow)

## PRs and branches
- #1880, branch `sums-tag-switch`, worktree `/Users/neosapien/dev/strata-sumswitch`: sums of a program (no type parameter) held in their own words, up to 6 (`sum_limit`). At ec3964bd0: full bootstrap before its last merge of main, `check.sh check examples` 190 ok. Cold builds against main 88572c632: blocks 155.7 M to 169.2 M, instructions even (271-274 G both).
- `generic-sums`, worktree `/Users/neosapien/dev/strata-gensums`, stacked on it: sums a type function makes (Flat's `View`) held in place; small wrapped integers no longer keep a sum in blocks. No bootstrap or check.sh yet.
- `flat-view-trial`, worktree `/Users/neosapien/dev/strata-flatview`: generic-sums merged with `flat-expressions` (#1853), with two fixes to the inline list read. Benches in `target/fb`, run by `target/ub/f.sh` (not committed): Flat makes no block per read or push and runs about 1.9 times boxed's instructions.

## How it works
- `fill_sum_words` decides before lowering. `sum_words`: by definition. `made_words`: by a made sum's first member. `tag_words`: by member tag, what construction reads. A sum in place in one round and not in the next (one that reaches itself) is `refused`: in blocks for good, so the rounds end. `settle_made_sums` does the same for sums made while lowering.
- `sum_of` gives the owner with its type arguments (`Index.made_owners` for a made member). `definition_words(owner)` is the one question; `sum_in_place` adds `Option[S]` of such a sum.
- `parts_of` reads a made sum's written members: the applied type's own payload is that same sum, and following it never ends.
- `sum_words_copied` and `sum_words_walked` copy and walk a sum where it lies, by its tag. `captured_kinds` gives the kind of each captured word. Landing pads call `strata$sum_drop:` and `strata$sum_dup:`.
- `AddressVariable.held` is the width of a `mut` parameter. `lower_dynamic_instance` sets its parameters' machine types.

## What still boxes in the whole program, so restarts lowering
`note_tagged` callers: a whole record listed in a sum (`sum_kind`), a contract value's subjects (`lower_dynamic_instance`), a crossing to C (`note_crossing`), a type argument of a core generic other than list, buffer, dict and set (`note_parts`), and one-word routines given an aggregate (`boxes_aggregate`: `copy_address`, `release_address` of a task's or an arena's result). `confused` holds the options. Lower-once needs all of them empty.
Idea for the one-word places, not tried: box the value there as a tuple of one element, whose release, copy and walk routines exist.

## Counted-word limit: 1 (`counted_limit`, records and each member of a sum)
Cold builds of main's compiler, 3 runs each. Limits 4, 3, 2, 1: 273, 269, 268, 251 G (medians); 155.1, 152.8, 140.0, 137.5 M blocks. 0 does not build: `noalloc` functions then make blocks. `Expression` holds two counted words, so it is a block again and `Option[Expression]` its pointer: item 1 below is now worth little, measure its sites first.

## Next
1. `Option[R]` and `Some[R]` of a record held in place: the pair (`InPair`, `pair_payload`) with more words, `None` writing zeros, so its counted words are fixed (`aggregate_words` one word further on). `Option[Expression]` makes about 5 M blocks, but `Expression` has the field `type_: Expression?`: a field whose type reaches its own record must be boxed where it is stored (approved by the coordinator).
2. `Result` and other generic sums: a member's type (`Ok[T]`) doesn't give its sum's width, so a value must be widened where it meets its declared type (`as_declared`).
3. Lower-once.

## Traps
- An agent's scratch folders get deleted: keep files in the worktree's `target/ub`.
- `tools/bootstrap.sh` needs `target/stage1` to 3 to be folders.
- `strata fmt compiler` takes minutes.
- Caches that depend on layout are emptied at the end of `fill_sum_words`. Branch `lower-type-sheet` (agent a79214d) adds more to empty: `l.answers`, `l.batch.made_machines`, `l.batch.noted`, `l.batch.layout_ids`, `l.batch.id_kind_keys`.

# Unboxed values: sums and tuples of a few words held in place

Goal: no block for a small value with a payload. Records of up to 8 words are already held in place (SPEC 10.2, `held_words`, MIR `Aggregate`, both backends pass up to 8 words in registers). What is still a block: a sum member with contents (`Ok(x)`, `Some(x)` of a counted or multi-word payload, `Register { .. }`, `Operand`), a tuple, and every record the program holds somewhere that boxes it (a list item, a sum listing it as a member, a generic parameter). The native backend's measurements put the count operations and allocations of these at the main cost of native-built code.

## 1. Which values are held unboxed

A sum type `S` (a named sum, `Option[T]`, `Result[T, E]`) or a tuple is held in place when all hold:
- Every member's payload (its fields packed as a record's are, SPEC 10.2) fits in `N - 1` words, so the value fits `N` words with its tag word. `N` is picked by measurement among 3, 4 and 6 (records keep 8).
- No member reaches `S` again through payloads held in place (recursion through a list, a `Ref` or a block-held record is a pointer word and allowed).
- `S` is not `distinct`, has no `align`, does not cross C, and is not a member with no tag of its own (`s64 | Missing` keeps its conversion).
- At most 4 counted words in any one member.

The existing word forms stay where they are cheaper: a sum of atoms (one word), `InWord` (a small integer in the member's word), `AsPointer` (`Some` of a block), `AsPayload` (`Some` of a word sum). They are one word with no block already.

## 2. Representation

- A value is an MIR `Aggregate { words: n }`: word 0 is the tag, words 1.. the member's payload, packed as the member's record would be. An atom of the sum is its tag, its other words undefined (never read: every reader switches on the tag first). The value is as wide as its widest member; there is no per-member width.
- `Option[T]` of a plain word keeps `InPair` (it is this rule with `n = 2`). `Option[R]` of a record held in place in `k` words becomes `k + 1` words, not a block (`InAggregateBlock` goes away).
- A tuple is a record with positional fields: its words, no tag word.
- Passed and returned in registers (`n` words, as records are), held in frame slots, and stored in place inside records, tuples, sum payloads and list items (a list's item width becomes `n` words; PR #1387's item code, with the count fix below).
- `match` reads word 0; a payload binding is `ExtractWord`s, no load. Building a member is an `Assemble`, no allocation.
- Equality and hash: switch on the tag, then the member's words only.

## 3. Counting

- The value is not a block: it has no header, no count of its own. Its counted words are counted, each by its own release routine.
- A record's counted words are fixed (`aggregate_words`: `[]CountedWord`). A sum's depend on the tag: `sum_words(S) -> [](tag, []CountedWord)`, one entry per member with counted words. Dup and drop of `S` switch on word 0 and act on that member's counted words; a member with none does nothing. When every member's counted words sit at the same positions with the same routines (common: `Result[String, Error]` where both are one pointer word in word 1), the switch is dropped and the words counted directly; null-safe count operations make an atom's word 1 harmless only if it is zero, so atoms then write zeros there (the one exception to "other words undefined").
- `aggregate_parts` gains the sums' entries (`strata$sum:` prefix); the count pass reads them where it reads records' today. This touches the count redesign: coordinate the shape of `CountedWord` lists first.
- "Held once" for in-place change applies per counted word, as for records.

## 4. `mut`, lending, `scope move`

- A `mut` variable of an unboxed type is a frame slot of `n` words; `mut` changes write its words (a payload field update is `InsertWord`, no copy-on-write since there is no block). A `mut` parameter is passed as records held in place are today: in and out in registers (the callee gives back its new words).
- Lending: a borrowed parameter of an unboxed type is its words; borrowing it borrows each counted word. The lent copies (`F$lent`) treat each counted word reached from a moved variable as reached from it: no new rule.
- `scope move`: a moved unboxed value is copied by its words into the task; its counted words move with it, nothing else is counted.
- Boxed at a boundary only where a value must be one word: a contract value, a closure capture, a value sent to another task, an arena input (`boxes_aggregate` today). Those box the value into a block there, not the type program-wide (today's `note_tagged` boxes the type everywhere; that is replaced step by step).

## 5. Steps (one PR each, staged)

1. SPEC + this plan; baseline numbers.
2. Sums as aggregates in registers, frames and payloads (`wrapper_of`/`held_words` for sums; `sum_words`; count switch). Lists still box them.
3. Tuples as aggregates.
4. Boxing at the boundary instead of program-wide (`note_tagged` narrowed).
5. List items of several words (rework of #1387: `get`/`at` return `Option` in place, which #1387 had to allocate).
6. Pick `N`.

## Laws (stated, no proofs in this work)

- `extract(assemble(member, payload)).payload == payload` for each member: building then matching gives the payload back.
- the counted words dup/drop of `S` visits are exactly `member_words(tag)`.
- `held_words(S) <= N` and a type held in place never reaches itself through in-place payloads.

## Measurement

Cold self-build of the compiler: allocations (`STRATA_ALLOCATIONS`) and instructions, LLVM-built and native-built compilers, alternating main and branch, both built the same day; heavy builds through `.claude/guard.sh 12000 1200`, one at a time.

## Step 4 in detail: box at the place, never the type

Today a record held in place is boxed program-wide (`note_tagged` fills `needs_tag`/`confused`; lowering restarts with them in `tagged`/`boxed`) when the program holds it:
1. as a whole member of a sum (`sum_kind`: `shape.whole`);
2. as the subject of a contract's dispatch (`impl` subjects, `tags_of`);
3. in a list, dict, set or as a generic or closure parameter (`note_parts` → `note_several_words`);
4. across C (`note_crossing`);
5. where a value must be one word: a copy for another task, an arena input, a capture (`boxes_aggregate`);
6. an option held as a pair that a sum of more members lists (`confused`).

Replacement, each local to the place, with no restart:
1. With step 2 the sum is an aggregate (tag + widest member). A record `R` seen as the sum is widened at that place: its words after the sum's tag word (in registers: free). Seeing a `List[R]` as a `List[S]` becomes a copy, as `List[s64]` as `List[s64 | Missing]` is today. **Needs a decision**: SPEC 10.2 now says a member's value carries its tag "with no conversion, so `List[Circle]` is a `List[Shape]` as it is". The other option keeps that rule: each record listed in some sum always carries its tag word and is padded to the widest sum it is listed in, decided from the type definitions before lowering (still no restart, but every `Circle` pays the tag word and padding).
2. Contract values: the value is boxed when it becomes a contract value (one allocation there), with the method table beside it.
3. Lists: step 5 (items of several words). Until then a list of `R` boxes each item at `push`/`put` and unboxes at reads (a local box, not the type).
4. C: copied into a block at the call, read back after.
5. Already local (`boxes_aggregate` sites); they stop noting the type and box the value there.
6. Falls out of step 2 (the sum holds the option's words in place).

## Status 2026-12-17 and what the four big sites need

Merged: distinct types are their underlying type (#1776), core's ranges held in place (#1793), atom payloads in the member's word (#1807), noting report at exit (#1785).

The four biggest sites left (cold self-build, about 22M blocks): `Node.ExpressionNode` (2 words), `Type.TypeNamed` (3), `TypeIdentity.NamedType` (2), `Instruction` (4, a record). Each is a list item (`[]Type` 146 uses, `[]Node` 92, `[]Instruction` 21, `[]TypeIdentity` 4), and a list boxes a multi-word value holding a counted word program-wide (`note_parts` → `tagged`; only a pair option, two plain words, is a list item of two words). `Type` and `TypeIdentity` are recursive (`TypeFunction { result: Type }`, `AppliedType { generic: TypeIdentity }`).

So Option 1 (sums laid out with one release routine per word, unused words zero) frees none of them by itself. In order, each a measured PR:
1. **List items of several words with counted words** (step 5): a list of `T` held in `n` words stores each item in `n` words; `item`/`get`/`put`/`push` read and write `n` words; the buffer's release/copy/walk visit each item's counted words (`aggregate_words`). Then `Instruction` is held in place (no sum needed). Remove `note_parts`' program-wide boxing for lists.
2. **Sums held in place (Option 1)**: `sum_layout(S)`: tag word, then per member its plain fields and counted fields at positions shared by release routine; `machine_type(S) = Aggregate { n }`; build = `Assemble`, match = `ExtractWord`, atoms and other members write zeros in the counted words they don't use; `aggregate_parts` gets the sum's fixed `[]CountedWord`, so the count pass needs nothing. Limits: `n <= inline_limit()`, counted words `<= counted_limit()` (raise for sums only if measured worth it).
3. **Recursive fields boxed at the place**: a field of type `S` inside `S` (or reaching `S`) holds a pointer to a block holding `S`'s words (one allocation where the member is built, as today's block). `reaching_itself` (branch unboxed-values) finds them.
4. Equality, hash, text, debug, copy/unique/release/walk instances over the sum layout; contract values, closures, tasks box at the place (`boxes_aggregate`).

## Status 2026-12-17 (afternoon): item 1 done, items 2-4 handed off

### Item 1: PR #1855 (branch `list-items-in-place`)
- A record held in place is a list item in its own words (`list_item`: `64 n` bits, core `item_bits` bound 512). The release, copy and walk routines visit each item's counted words (`item_words`, `item_word_offset`). In a walk, the position is re-read from a slot in each block, because MIR values do not cross blocks.
- core's `retain`/`release` of an aggregate count each counted word: `ExtractWord`, then `set_kind` with the word's release, because the count pass reads the kind.
- `counting_class` shares list bodies per release routine for aggregate items.
- The routines below give or take the machine type rather than a word: hash/order `item` calls, value calls (closures), `strata$show`, `strata$less`, and a member used as a function. `note_parts` no longer boxes for lists, buffers or function types.
- Measured on a cold self-build: blocks 208.9M -> 193.0M (Instruction, RecordField, Token and the parse `Ok` are gone). Instructions about even.
- Not refreshed: core/collections proofs (bounds 128 -> 512).
- Method: compilers built with `STRATA_NOTE_ALLOCATIONS=1`, cold run with `STRATA_ALLOCATIONS=1` and a fresh HOME. The base is a stage 2 of the merge-base source (`git archive` into scratch). A bootstrap after main moves needs a current seed (`STRATA_SEED=` a recent main build).
- What still boxes `Expression` (traced with a temporary `dbg` in `note_tagged` callers): `Dict` items, and task copies/captures (`boxes_aggregate`).

### Why Option 1 frees none of the big sum sites
- Node: every member wraps one counted word in word 1, each with a different release routine. The positions conflict, so Node is not in place under Option 1. ExpressionNode is the largest site left, about 9.3M blocks.
- Type / TypeIdentity: about 5-6 distinct releases (`[]Type`, `[]RecordField`, `[]FunctionParameter`, boxed `Type`, `Expression`'s words), so more than `counted_limit` 4. They are also recursive (item 3).
- Option 1 covers only sums whose members line up (Result/Option of records in place, `Result[String, Error]`).

### Decided (user via coordinator): the tag-switch counting
- A sum held in place: `machine_type = Aggregate { n }`. Word 0 is the tag; each member's payload or fields are packed from word 1 (as the member's block lays them out, without the tag). n is the widest member.
- Kind: `Counted { release: "strata$sum:<S>" }`. Lowering generates by-hand `strata$sum_dup:<S>` and `strata$sum_drop:<S>`. Each takes the n words, switches on word 0, and dups or drops that member's counted words (an atom has none).
- In `backend.mir.parts` `spread_instruction`, a Dup/Drop of a value whose release has the `strata$sum:` prefix becomes a Call of that routine instead of per-word parts. When all members line up, keep Option 1: fixed `aggregate_parts`, inline. parts.strata is free (the count agent is done). Tell acc66891fd0792793 which functions change.
- Existing pieces to extend: `tag_of` already reads word 0 of an aggregate. `InPair` (`wrap`/`unwrap`, `as_declared` pairing an atom with a zero word) is the 2-word precedent. Add a `Wrapper` for "in the sum's words" and make `as_declared` assemble atoms to n words.
- Record members (TypeNamed { .. }) are tagged records today (`needs_tag`, block = tag + fields from word 1). Held in place, their aggregate is that block's words. Field reads become `ExtractWord(slot.word)`: block slots, no `-1`. Patterns, construction and field update need the same switch.
- Per-instance routines to audit for the in-place layout: equality, hash, text/debug, order, copy, unique, release, walk (`member_shapes`, `parts_of`, `count_parts`). Contract values, closures captures and tasks box at the place (`boxes_aggregate`).
- Item 3: a field reaching its own sum holds a pointer to a block of the sum's words, allocated where the member is built.

### Leftovers
- BUGS.md (in #1855): a comprehension that spawns inside `scope { }` stops lowering.
- The scratchpad is shared between agents: keep files in a subfolder of your own (`scratchpad/ub` was this one's).

## Status 2026-12-17 (evening): tag-switch sums, first cut (branch `sums-tag-switch`, worktree /Users/neosapien/dev/strata-sumswitch)

Agreed with the lowering agent a06964246eda712aa: records keep one definition-only layout; the holder carries the tag. I own `wrapper_of`, `note_tagged`, `held_words`, `in_several_words`, `sum_kind` on this branch. Its follow-up `lower-once` (attempt loop removal) stacks on this branch once `needs_tag`/`confused` stay empty; ping it when the PR is up. Whole records listed in a sum are its part. It asked: box at the place, never feed `needs_tag` for sums (this first cut still feeds it, see below).

### What the branch does (commit 2457dcd2a, builds a working stage 3; check-mir clean)
- `fill_sum_words` (end of `fill_tables`): `sum_words: Dict[Id, usize]` for non-generic sums outside core/std, not distinct/align/atoms-only, every member an atom or a declared member whose payload is held `InBlock` (`word_wrapper_of`) or a record member; width = 1 + widest member's block words (`member_words`, `stored_words`), at most `sum_limit()` (4). A member field/payload that is itself a sum held in place is refused (`stored_in_words`). A record with a field of a sum held in place is a block (`held_words` returns 0). Rounds until stable (records and sums affect each other); then clears batch caches. `tag_words: Dict[Int, usize]` maps each member tag to its sum's words. `l.tagged` containing a sum key means boxed (restart).
- `sum_in_place(l, type_)`: via `sum_of` (owner of a member/atom, or a written `sum(...)` of members of one sum — needed: a match result's type is such a sum).
- `own_machine_type`, `own_size_kind`, `list_item`, `item_words` (field `sum`), `payload_in_word` (false for these) know the width.
- Build: `filled_block`/`make_record_block`/`atom_of` assemble `[tag, words..., zeros]` when the tag is in `tag_words` (`assembled_member`).
- Read: `emit_load` in mir/builder.strata reads words out of an aggregate address (ExtractWord), so every member/field read path works unchanged (block offset k = aggregate word k).
- Count: kind `Counted { "strata$sum:KEY" }` (`in_place_sum_kind`, Plain when nothing counted); `aggregate_parts` gets `[]` for it; `sum_count_routines` (in `lowered_program`, NOT at kind time: replayed instances lose routines pushed there) makes by-hand `strata$sum_dup:KEY`/`strata$sum_drop:KEY` switching on word 0 with `parts_of`; `Part.words` > 1 for a nested sum part → call. parts.strata `sum_count_call`: Dup/Retain/TakeOut -> dup call, Drop/Release -> drop call (TakeOut as dup is always correct: the block keeps its holder). core `retain`/`release` of a sum (list `copied`) call the routines (`lower_count_operation`). List release loops call drop on each item's words.
- Boxing: `note_tagged`, `boxes_aggregate` (copy for task, walk, captures), list copy/walk routines put the sum key in `needs_tag` (restart, attempt loop). `with_members` adds member/atom keys to the replay `reaching` set (without it a replayed list routine kept the in-place kind of a now-boxed sum).
- Not done: unwinding `drops_of` leaks a sum's words on a panic unwind (parts entry is `[]`).
- Main had 12 `mut` argument errors in lowering at 8137baf (fixed on this branch: `mut l` / `machine_type(mut l, type_: x)`).

### Measured (cold self-build, STRATA_NOTE_ALLOCATIONS compilers, base = same source with `fill_sum_words` off)
- base 196.8M blocks, 393.1G instructions; branch 216.6M blocks, 424.9G. A regression: not mergeable yet.
- Causes seen: (1) `Option[S]` of a sum now in place is `Some` in a block (was AsPointer, no block): e.g. `get<mir#16> Some (5 words)` 1.76M; (2) records with a sum field became blocks (`held_words` rule); (3) more lowering work (extra/longer attempts from sum notes: 27 sums noted, mostly by Dict/Set items `core:collections#44/#46`, `mir#12` Kind in 18 functions).
- Node (`syntax.walk#1`) is NOT in place: members are 1..5 words (ExpressionNode 1, Parameter/Field records 4-5), so it needs 6 words; at `sum_limit` 6 it still was not in place in the measurement (check whether it is noted then).

### Next, in order
1. `Option[S]`/`Result` of an in-place sum: niche (None = a spare tag in word 0, Some(S) = S's words: AsPayload over aggregates; `payload_tag`, `atom_of`/`as_declared` for None, `sum_tag`) — or generic sums held in place (below) with `Option[S]` = n+1 words.
2. Generic sums (coordinator priority: Flat's `View[T, Kept]`, a made sum in core, all plain words): `sum_in_place` per concrete type (cache by identity; member types carry the sum's arguments: `payload_type(index, type_, key)`), and construction must know the sum's words from the type, not `tag_words` (tag -> words is per definition). Pass the width through `wrap` (Wrapper `InSumWords { words }`) and `make_record_block` callers.
3. Records keep sum fields in place (nested aggregate; `aggregate_words` would need tag-dependent parts -> give records a `strata$sum:` style routine too, or keep record words fixed by boxing only the field).
4. Wide members boxed inside an in-place sum (Node: ExpressionNode 1 word, Parameter 5): a member wider than the limit holds a pointer to its usual block in word 1; reads of that member load through it.
5. Box at the place instead of `needs_tag` (agreement); Dict/Set items of several words.
6. Item 3 (recursive fields) and Type/TypeIdentity.
Tools: scratch scripts in scratchpad/sw (`loop.sh`, `bis.sh` bisects in-place sums by position, `meas.sh BIN OUT`); `STRATA_POISON=1` finds count bugs (it found the `copied` retain one).

### Update (later the same evening, commit after e677297b0)
- `Option[S]` of a sum held in place is now S's words (`AsPayload` over aggregates): `None` is its own tag in word 0 with zero words (`atom_of`, `as_declared`), `sum_tag` reads word 0; `sum_in_place` of `Option[S]`/`Some[S]` (also a written `Some[S] | None`, `option_payload`) is S's width, only when S itself is a program sum in `sum_words` (an option of an option stays a block). `sum_kind` takes the in-place kind only for keys in `sum_words`, so `Option[S]` gets S's kind through `pointer_member`. Test: scratchpad/ub2/t5.
- Measured again: base 196.9M blocks / 394.0G instructions; branch 215.3M / 424.8G. The `Some` blocks are gone; what is left is more lowering work: every site of the walk/lowering grows 10-20% (`walk.node` ExpressionNode +0.9M, `copied` +0.7M, `replay.type_mentions` 1.4M new, `alignment_of` Ok 1.3M new): sums noted by Dict/Set items and task copies (`needs_tag`) cost restarts/replays. So the next step is item 5 first: box at the place, no `needs_tag` for sums (or decide before lowering which sums a Dict/Set/copy holds), then measure again before anything else.
- Scratch tools moved to scratchpad/ub2 (sw was deleted by someone): `loop.sh [1]` (seed->stage1[->stage2 check-mir]), `meas.sh BIN OUT`, base built from the branch with `fill_sum_words` off.
