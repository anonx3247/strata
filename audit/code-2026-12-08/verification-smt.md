# Audit: compiler-next/verification (smt, obligation, static, fuzz, run, samples)

Read-only audit; nothing was run. Paths relative to compiler-next/verification/.

## 1. HIGH (soundness) - CONFIRMED - obligation/walk.strata:2783-2793, 3700-3735 (run_loop)
**Defect:** `continue` sets `frame.guard = walk.no`. With an explicit `decreases`, the Terminates goal (`after < before && 0 <= before`) is obliged at the end of the body under the merged guard, which leaves out every path that ended by `continue`. Only the inferred-measure branch checks `continues(body)`.
**Failing scenario:** `while i < 10 decreases 10 - i { if i == 5 { continue }; i += 1 }` loops forever at i = 5. The termination obligation is stated only under `!(i == 5)`, so it is proven. Then `ensures` and laws in the function become Proven instead of ProvenIfItEnds.
**Fix:** at `Continue`, oblige the measure decrease, using the `before` term of the loop being run (keep it in the frame). Or block Terminates when `continues(body)`, as the inferred branch does.

## 2. HIGH (soundness) - PLAUSIBLE - obligation/walk.strata:3897-3920 (`for` loops)
**Defect:** `run_loop` states a Terminates obligation only when `condition` is `Some`, which means `while` loops. A `for` over any `Iterable` gets no termination obligation at all. SPEC.md 3190 says a `for` in a proof needs a `FiniteIterator`.
**Failing scenario:** `for x in endless_iterator { ... }` in a function with an `ensures`. Nothing makes its termination unproven, so the `ensures` is Proven when it should be ProvenIfItEnds. (PLAUSIBLE: I did not check whether the type checker already refuses a non-finite iterable in `for`.)
**Fix:** state Terminates for `for` unless the iterable is a list, a range or a `FiniteIterator`.

## 3. MEDIUM (soundness, latent) - CONFIRMED pattern, PLAUSIBLE trigger - obligation/walk.strata:741, 759, 774, 1077/1082, 1258, 2049, 2522, 2861, 3321/3339 and others (27 `except walk.yes/no` sites)
**Defect:** when `apply` fails (wrong sort or missing term), the walk puts a logical constant in its place. Several of these favour proof:
- range goal `low <= v` / `v <= high` -> `yes` (1077/1082): the IntegerInRange goal becomes trivially proven.
- `either` -> `yes` (759), used for user `||` and `==>` (3321/3339): the goal `a || b` becomes true.
- `both` -> `no` (741), and `negation` -> `no` (774), as in the after-loop fact `!cond` (3913): a false fact proves everything after it.
- `IsConstructor` -> `yes` (1258): an arm's guard becomes true for every value.
- a global constant -> `yes` (2861): an Int constant read as Boolean `true`.
Today the sorts are checked upstream, so each trigger needs a sort mismatch elsewhere. But REBUILD rule 10 ("no default yes") is broken structurally.
**Fix:** on failure, use `fresh(...)` for values and facts. For goals, set the obligation's `blocked` reason (unknown: not encoded). Never use `yes` or `no`. State this as a law: the goal of a blocked obligation is never `yes`.

## 4. MEDIUM (correctness, false refutation) - PLAUSIBLE - smt/logic_sorts.strata:246-247
**Defect:** `String` is `Seq Int` with no fact that its elements are bytes (0..255) or valid UTF-8.
**Failing scenario:** an obligation such as `s.bytes()[i] < 256`, or anything that depends on bytes being in range, gets a z3 model with element 300. That model is reported as Refuted, and the refutation is not in `walk.gaps`, so `doubt_of` keeps it. (List elements are fine: `sequence_read` adds the element type's facts on each read.)
**Fix:** take range facts on string element reads, as for lists. Or record String element reads in `gaps`, so that a refutation resting on one is doubted.

## 5. LOW (divergence/UX) - CONFIRMED - run.strata:67-107 (`read_options`)
**Defect:** unknown arguments are ignored without a word.
**Failing scenario:** `verify --require-proven` (a typo) or `--requires proven` runs without the requirement and exits 0 even with unknowns.
**Fix:** return an error for any argument starting with `--` that is not an option.

## 6. LOW - CONFIRMED - fuzz/cases.strata:250-271 (`machine_range`)
**Defect:** s64, u64 and usize cases stop at 2^62 (and s64 at -2^62). Overflow at the real extremes of the 64-bit types is never generated.
**Failing scenario:** `fn f(x: s64) -> s64 { x + 1 }` is never fuzzed at `s64::MAX`. This loses refutation power only; it is not a soundness problem.
**Fix:** generate the true ends. The generator uses unbounded Int.

## 7. LOW (repo rules) - CONFIRMED - samples.strata (whole file; e.g. `terms_are_shared` :180, `wrong_sorts_are_refused` :204, `static_beside_solver` :789)
**Defect:** these are example-based checks on sample terms, for properties that do not touch the outside world (hash-consing, sort refusal, rung 1 agreeing with z3 on samples). CLAUDE.md says "prove instead of testing": they should be laws (e.g. `apply` refuses wrong sorts; `static_sound` already exists). Only the parts that call z3 or the disk belong in a sample run.
**Fix:** replace the pure checks with laws next to the functions. Keep only the z3 and cache-folder stories.

## Checked and found sound
- `verdict_of`: Proven only on `unsat`, unknown and timeout are Unknown, and laws state this (smt/verdict.strata:137-170).
- `read_answer`: an error group before the verdict gives Failed, never a guess.
- `/` and `%` are SMT `div`/`mod`, which are Euclidean and match SPEC 7.3. Divisor-not-zero is obliged.
- Sized-int arithmetic: on unbounded Int, with an IntegerInRange obligation on the result. Widening conversions are the identity.
- Rung 1: stand-in variables are only for proving, refutations are re-checked in a world, and integer reasoning is exact (no Real sort exists).
- `--require proven` and the counts (run.strata:274-317).
