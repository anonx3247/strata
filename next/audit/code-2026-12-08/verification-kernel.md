# Audit: compiler-next/verification/kernel + evidence, ladder, proof_cache, proven_checks

Read-only audit of origin/main (worktree /Users/neosapien/dev/strata-audit/next). Paths below are relative to compiler-next/verification/ unless they say otherwise.

kernel/core.strata (the trusted part) was read in full: de Bruijn lift/instantiate, recursor_statement indices, iota reduction for groups, the J statement and its reduction, the integer axioms, IntegerRecursor/Step, Pi formation (predicative max), positivity and field-size checks, define/declare/admit and basis tracking. I found no way to prove False in it. The untrusted steps (steps.strata `proven`) always end in `core.prove`. The findings below are about the cache and check-removal path around it, plus divergences and rule breaches.

## HIGH

### H1. CONFIRMED: `verify --rung X` ignores the setting for definitions reused whole from the cache
- Where: ../command/verify.strata:299-342 (`kept_lines`), used at verify.strata:461. The cache side is ladder.strata:205-236 (`kept_for`), which does check `may_decide`.
- Defect: `kept_lines` reuses every kept verdict of a definition whose code hash and depends still match. It never consults `settings.only`. Only the per-obligation path (`kept_for`, which run.strata uses) honours `--rung`.
- Scenario: `strata verify` proves the rung-1 soundness laws with Z3 (rung 2), and the verdicts are cached. Then `verify --rung kernel` reports them as `proven` from the cache. SPEC.md 8.6 needs these laws "proven by the kernel alone, `verify --rung kernel`", so rung 1's trust silently comes to rest on Z3. The law `only_the_named_rung_stands` (ladder.strata:342) holds only for `kept_for`, not for the path that actually runs.
- Fix: pass `settings` into `kept_lines`. Skip reuse (return None) when an entry's rung is not allowed by `may_decide`. Alternatively, reuse kept verdicts through `kept_for` alone.

### H2. PLAUSIBLE: kernel laws over machine integers have no range side conditions
- Where: kernel/translate.strata:538 (`named_type_made` maps u8…s64/usize to `Integer`) and translate.strata:1622-1670 (`operation`: `is_integer` is true for machine ints, so `+ - *` become unbounded `Integer.add`/`multiply`).
- Defect: SPEC.md 7.x (line ~1984) says an operation whose exact result leaves the range panics. The kernel proves the law as if the arithmetic were exact and unbounded. The refinements give range hypotheses on the parameters only, never on intermediate results.
- Scenario: `law l(a: u8) holds a + 1 > a` is proven `[kernel]`, yet `l(255)` panics instead of holding. Whether this is unsound depends on whether the range obligation of `a + 1` inside a law is stated and checked elsewhere. I did not trace that, so this is PLAUSIBLE.
- Fix: add the range of each machine operation's result as a precondition of the translated law (or translate it as an obligation). Alternatively, refuse machine-int arithmetic in kernel statements until that is done.

## MEDIUM

### M1. CONFIRMED: the laws in proven_checks.strata are false as stated
- Where: proven_checks.strata:223-233 (`proven_removed`) and 209-219 (`checks_removed_only_when_proven`).
- Defect: `proven_removed` claims every kept `CachedProven` entry's check is left out. `proven_checks` (lines 65-84) skips whole definitions in three cases: the code hash changed; a depend's hash changed; an invariant is unproven without `--check-invariants`. A node's check is also kept when another part of it is unproven.
- Scenario: a cache holds a proven assert at node 7 of `f`, then `f` is edited. `kept_verdicts` still contains the entry, but `proven_checks` omits the check. That is correct behaviour, but it falsifies the law.
- Fix: restate the law with the conditions the code applies: the code hash matches, the depends match, and every entry with the same check is proven.

### M2. CONFIRMED: the cache drops `facts_contradict`, so the vacuity note is lost on a cache hit
- Where: ladder.strata:100-106 (`kept_verdict` sets `facts_contradict: false`) and ladder.strata:119-131 (`kept_form` does not store it).
- Scenario: an obligation is proven only because its facts contradict (static rung `StaticProven{facts_contradict:true}`, or a Z3 core without `goal`). The first run prints the note (smt/verdict.strata:91). Every later cached run prints a plain `proven`.
- Fix: for rung 2, recompute it as `!core.contains(goal_name())`. Otherwise store a flag in the cache record (this needs a format change).

### M3. CONFIRMED: rung-3 verdicts are reused from `strata.proofs` without the term being checked again
- Where: ladder.strata:100-116 (`kept_verdict` returns `Proven{rung: Kernel}` from the cache) and the `kept_lines` path.
- Defect: SPEC.md 8.5 says "A proof's term is cached … and a term read from the cache is checked again". Here no term is kept, and the bare verdict stands. Code hash and stamp keying makes this a trust-the-cache issue rather than a direct hole. It still diverges from the spec, and nothing ties the verdict to the version of kernel_core or translate (only `prover_version()` = "next-prover 4", bumped by hand).
- Fix: either keep and re-check the term as 8.5 says, or amend the SPEC. At minimum, derive the prover version from a hash of kernel/*.strata and the translator.

### M4. CONFIRMED: evidence.strata is a second, incompatible proof-cache format with the same magic bytes
- Where: evidence.strata:19-110 against proof_cache.strata:3,105-108.
- Defect: both write `STRATA 2 2` (format 2, kind 2) with different layouts. evidence.strata has no definition key, part, what, named, origins or definitions table, and its rung range is 0..3, not 0..4. Nothing imports `verification.evidence` (grep finds no user), so it is dead code. It also contradicts the module doc of proof_cache.strata.
- Fix: delete the proof-cache half of evidence.strata, and keep only the certificate if it is wanted, or merge it into proof_cache.strata. This is also a duplicate-definition breach of the repo rules.

## LOW

### L1. CONFIRMED: law `cache_round_trip` is false for large numbers
- Where: proof_cache.strata:498 against `read_unsigned` (lines 211-213, which refuse values >= 2^64).
- Scenario: `node`, `part` and `what` are `Int where it >= 0` with no upper bound. `encode` writes `node = 2^64`, and `decode` returns `NotCanonical`.
- Fix: refine these fields to `< 2^64`.

### L2. CONFIRMED: `ladder.keep` writes `what: 0, named: ""` for every verdict
- Where: ladder.strata:135-153.
- Defect: `what` 0 is a call check in proven_checks.strata:100, so a cache written through `decide` would mark every obligation as a call check. Today command/verify.strata rebuilds its entries with `kind_code` (verify.strata:631-650) and uses only a scratch cache with `decide` (verify.strata:255). This is a trap waiting for a caller, not a live bug.
- Fix: take `what` and `named` from the obligation's kind in `keep`, or make `keep` refuse to write to a cache that is persisted.

### L3. CONFIRMED: `origin_stamps` keeps only the first stamp per origin
- Where: smt/facts.strata:136-145, used by ladder.strata:150 and :218.
- Defect: two facts with one origin but different stamps (for example a walk frame stamped `code` and the interface stamp) are recorded with one of them only. The replay's `changed` list can then miss a changed fact, which falls back to the full query. This costs time and is not a soundness issue.

### L4. CONFIRMED: the comment on `default_fuel` states a false fact about the code
- Where: kernel/core.strata:108 ("The reduction steps one check may take").
- Defect: `infer`, `convertible` and `weak_head` each hand `fuel - 1` to every sub-call, so the bound is on depth, not total steps. One check can take exponentially many steps, which is possible denial of service on a crafted proof. This also breaches the rule that comments do not state facts about code.
- Fix: thread a single fuel counter (return the remaining fuel), or state the depth bound as the contract.

### L5. CONFIRMED: kernel/goals.strata is an example-test suite inside the kernel
- Where: kernel/goals.strata (1417 lines). Its header reads "The kernel's tests … the kernel's laws tried on examples", with `expected(name, holds_, …)` checks such as lines 945-950 and 1148-1185.
- Defect: CLAUDE.md says "Prove instead of testing". The laws in core.strata (`no_oracle_no_basis`, `admit_keeps_constants`, `define_keeps_constants`, …) are being exercised by examples instead of proven.
- Fix: keep the classic-goal proofs as `verify` inputs, and drop the law-on-example checks once the laws are proven.

### L6. CONFIRMED: stale module doc in command/verify.strata:1
- Defect: the doc says `strata.proofs` "is read and written only under `--cache`". The code (verify.strata:385) caches by default and turns it off with `--no-cache`.

### L7. CONFIRMED: types and functions without doc comments in the trusted core
- Where: kernel/core.strata: `ConstructorEntry`, `InductiveEntry`, `inductive_entry`, `constructor_entry`, `integer_step`, `integer_equal`.
- Defect: breaches the CLAUDE.md doc-comment rule.
