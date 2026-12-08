# Audit: compiler-next/backend (lower, mir, llvm)

Scope note: read-only, effort-limited audit. Fully traced: machine-integer lowering (lower_integer, divide, shift, narrowed, outside_width, fits), integer/double primitive dispatch, conversions, LLVM text for arithmetic/compare/overflow/float rounding, count fast paths. NOT traced in depth: mir/count.strata (reference-count pass, 1845 lines) and most of lower/module.strata (9.5k lines) outside numbers.

Traced and found CORRECT (no finding): add/sub/mul/neg overflow checks (llvm *.with.overflow for 64-bit, range check for narrower widths); Euclidean div/rem for signed and unsigned values, including the s64 MIN / -1 check and the rem-by--1 divisor rewrite that avoids LLVM srem UB; shifts (count >= width gives 0 or sign bits; negative counts treated as huge); wrapping ops narrowed with sign extension; min/max bit tricks; checked conversions (all from/to signedness and width combinations); runtime-call operand swap for gt/ge; i64 constant for -2^63.

## 1. MEDIUM, CONFIRMED: only widths 8/16/32/64 exist, every integer held in an i64 word (divergence from SPEC 7.3)
- compiler-next/backend/lower/numbers.strata:7-26 (`integer_kind`), lower/module.strata:9027-9030 (`lower_integer` assumes a 64-bit word).
- SPEC 7.3: `Signed[n]`/`Unsigned[n]` for any n in 1..128, lowered to LLVM `i<n>`, arithmetic above 64 bits is LLVM's.
- Scenario: `x: s128 = 1 << 100` or any `u37` primitive: `integer_kind` gives None, `integer_primitive` gives None, lowering reports "the primitive ... has no code" and emits constant 0.
- Fix: parse `sN`/`uN` generically (width from the name), carry the width into MIR as a value type `i<n>`, and emit LLVM on `i<n>` instead of masking an i64. The narrow-width masks (`narrowed`, `outside_width`, `2 ** width`) disappear once LLVM types carry the width.

## 2. MEDIUM, PLAUSIBLE: count fast path takes any even word >= 2^20 for a block address
- compiler-next/backend/llvm/text.strata:404-440 (`@strata.dup`, `@strata.take`, and the drop counterpart).
- The inline test is `(v & 1) == 0 && v >= 1048576`; then it loads `v - 8` as a count. Safety rests entirely on the lowering never giving a `Plain` word (an s64, a u64, a function address from `FunctionAddress`, a double's bits) a `Counted` kind. A float's bits are even and huge for most values (e.g. 2.0 = 0x4000000000000000).
- Scenario (not traced to a concrete program): any path where a generic value or a union member holding an s64/f64 word is retained or released through a counted kind turns into a wild load and possibly a write (`store %next`) at that address: memory corruption, not just a crash.
- Fix: state the needed invariant where it is checked: a law over `mir/count.strata`'s output that every Dup/Drop/Take operand has a Counted kind whose values come only from allocation, a Counted parameter, or a load from a Counted field; or tag plain words explicitly. At least a debug-build check that the address lies in the runtime's heap range instead of `>= 2^20`.

## 3. LOW, PLAUSIBLE: bf16 rounds the double result once, SPEC says compute in f32 then round to bf16
- compiler-next/backend/llvm/text.strata:254-260 (`FloatRounded`: `fptrunc double -> bfloat`), driven by core's `finite_in(_, 17)`.
- SPEC 7.3: "bf16 computes each operation in f32 and rounds the result back to bf16". exact -> f64 -> bf16 and exact -> f32 -> bf16 differ on rare double-rounding ties (an f32-rounded value lands exactly on a bf16 midpoint).
- Fix: for format 17 emit `fptrunc double to float`, then `fptrunc float to bfloat`, then extend; or change the spec to the single rounding (which is the more accurate one). Same question applies to f16 only if the spec ever says "compute in f32" for it (it doesn't today).

## 4. LOW, CONFIRMED: Int `shl` by a count over 64 bits panics with the wrong message, even for 0
- Interface with runtime: lower/numbers.strata:100 maps `Int.shl` to `strata_int_shl`; runtime/runtime.c:1767 calls `strata_int_word(count)`, which fails "an integer does not fit 64 bits".
- Scenario: `0 << (1 << 70)` (Int) panics instead of giving 0; `x >> (1 << 70)` (Int) panics instead of 0 / -1. SPEC 7.3: bit operations never panic.
- Fix (in core/lowering, not runtime.c per repo rule): give the count's saturation in core (`if count >= 2**63 ...`) before the call, or decide `shr` by a huge count to 0/-1 and `shl` of 0 to 0 in core.

## 5. LOW, CONFIRMED: `Int` division by zero has no fuzz-site note and no skip when proven
- lower/numbers.strata:91-95: `Int.div`/`rem` are bare runtime calls; the zero check lives in runtime.c `divide_numbers` (fail_division). `divide` in lower/module.strata:9192-9220 (the machine-int path) records `divisor_site` and drops the check when proven; the `Int` path does neither.
- Effect: a proven `Int` divisor still pays the check (SPEC 7.6: a proven check never runs; SPEC 14.5: "no code at all for a proven check"), and a fuzz build gives no site for an `Int` division by zero.
- Fix: lower the zero test for `Int` in the backend (`strata_int_equal(divisor, 0)` or the tagged-small test `divisor == 1`) under the same `divisor` key, and call an unchecked runtime entry.

## 6. LOW, CONFIRMED (rule: generics over copies): the two checked-conversion arms are near copies
- lower/module.strata:5210-5310: `CheckedFromInt` and `CheckedConversion` each build the branch, `Ok(wrap ...)`, `Err(OutOfRange)` and the join slot with ~45 identical lines; only the fit test and the Ok payload differ.
- Fix: one function `checked_result(mut l, mut f, fits: ValueIndex, payload: fn(...) -> ValueIndex, kind: IntegerKind)` or pass the computed payload block.

## 7. LOW, CONFIRMED (rule: comments state facts instead of laws)
- mir/count.strata:61: "The routine `counted` gives balances: on every path to a return each value ... is given to one place or dropped once ..." No law in mir/count.strata states this; it should be a law over `mir/model.strata`'s `run` (the existing `counted_never_stuck_on_freed` / `counts_are_invisible` cover safety, not balance / no-leak).
- llvm/text.strata:404: the doc of `count_lines` describes behaviour as fact ("a word that is no block's address (odd, or below the first block's) is left alone"); that is the invariant of finding 2 and belongs in a checked contract.
- mir/module.strata:99: "A `Plain` word is never the address of a counted block" is the key invariant for finding 2, stated in prose only.

## 8. LOW, CONFIRMED: `l.next` keys for range and divisor checks are computed at two places
- lower/module.strata:9038 (`ranged`) and 9192 (`divisor` key) both read `l.next` at different times inside one lowering; correct only while nothing between them advances `l.next`. `stop_when` for the divisor runs before the s64 MIN/-1 check, which uses the earlier `ranged`. Today consistent; fragile.
- Fix: compute both keys once at the top of `lower_integer` and pass them down.
