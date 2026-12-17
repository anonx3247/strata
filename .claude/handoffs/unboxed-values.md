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
