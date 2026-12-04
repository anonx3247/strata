# Gaps found in the new compiler while writing the prover

Each is valid code by SPEC.md that `next0` refuses or the lab backend does not build, with the smallest example and what the prover does instead.

1. **A refined type as a dict's value.** `next0 run` fails in the lab: "not compiled yet: `>=` on this type, in `it >= 0`".

   ```strata
   type Place = Int where it >= 0
   type Store = { ids: Dict[String, Place] }
   fn empty() -> Store {
     Store { ids: Dict {} }
   }
   fn main() {
     print_line(f"{empty().ids.len()}")
   }
   ```

   Instead: `terms.Terms.ids` is a `Dict[String, Int]`.

2. **A binding made by `is`, read after `&&`.** `next0 run` fails in the lab: "unknown variable `pieces_9`".

   ```strata
   law first_word(output: String)
     holds read_listed(output) is Some(pieces) && pieces.len() > 0
   ```

   Instead: a `match` with both arms.

3. **Assigning through a nested place.** `next0 check` refuses `mut store.marks[id] = true` ("assigning through a nested place: not built yet"). SPEC.md 2.8 gives its core form.

   Instead: the list is bound, changed and assigned back.

4. **A law takes one `requires`.** SPEC.md 2.3's grammar says so (`[ "requires" expression ]`), while a function takes several. Not a compiler gap: a difference to settle. The laws here join their conditions with `&&`.

5. Closed: the prover reaches the outside world through std's capabilities (`Process` for `$STRATA_Z3`, the PATH and z3; `Files` for `strata.proofs`).

6. **A law that calls a function reaching the outside world.** `next0 build` fails: "lab backend: a call that reaches the outside world, outside a function". A law over `ladder.decide`, which runs the solver through `run_program`, can't be emitted.

   ```strata
   fn asked(_text: String) -> Bool {
     run_program("/bin/echo", [_text], "") is Ok(_)
   }
   law asking_never_fails(text: String)
     holds asked(text)
   ```

   Instead: the ladder's laws are stated over its pure part, `kept_for`.

7. **`text_of_bytes` has no lab code.** `next0 build` fails: "core's primitive `core_text__text_of_bytes` has no lab code in `lab_primitives`".

   Instead: `proof_cache.read_text` decodes UTF-8 itself and builds the text with `String.from_code_point`.

8. **`assert` and an assignment are no arm of a `match`.** `Some(x) => assert p,` and `None => found = true,` are refused ("expected an expression"). SPEC.md 2.5 makes an arm's body an expression, so this follows the grammar; the arms here are blocks.

## Found while moving into the compiler (LLVM backend, core)

9. **`old` in an `ensures` is not lowered.** "backend: a form the backend does not lower yet, in next:bytes.write_all": so nothing that reaches `bytes.write_all` builds, `hashes` among it. Instead: `interim_hashes`, and `strata.proofs` only under `--cache`.

10. **A `mut` argument overlaps any other argument with the same root**, a different field too: `sort_of(mut walk.terms, walk.index, type)` is refused. SPEC.md 6.11 speaks of overlapping places. Instead: the two are fields of one record passed whole.

11. **A contract is run at every call** in a built program: a `requires` that reads a whole store (`well_formed(terms)`) makes each call linear. The prover's hot functions state such conditions as laws only.

12. **`mut xs[i] = v` copies the list** (`Index.set` is `self = self.with_item(…)`): 200 000 assignments into a list of 1 000 allocate 1.6 GB without the collector. `smt_terms.reached` and `static_rung.closed` do this.

13. **`x or d` is refused on a `Result`** (`except` is its form), and a statement (`for`, an assignment, `assert`) is no arm of a `match`: both as the grammar says.

## Found in round 3

14. **`walk_function` kept the obligations of the function before a `?primitive` one**, so each primitive repeated them: core's count of 998 held 327 copies of one unknown. Fixed; the counts of round 2 are not comparable.

15. **Rung 1 named a term it does not read by its printed text**, which writes a shared term once for each use: `lex.read_number` took 18.7 s for 4 obligations (610 ms once a stand-in is named by its place in the store).

16. **`next verify next/compiler-next` whole does not finish**: the guard stops it at 3.2 GB after 93 s (231 functions in). Nothing is freed between functions, and `elaborate.package_problems` alone takes 37 s to decide 6 obligations. One module at a time works.

17. **A refutation that rests on a loop's state** (a local the loop changes, with no invariant that bounds it) was reported refuted with a state no run reaches. It is unknown now ("the state of a loop: an invariant is missing"), as is a refuted measure the encoder chose itself.

18. **Not settled, for the user**: bounds the runtime could promise (`strata_allocate` and a text's address below 2^48, `hash_of` never negative, `int_of(int_word(n)) == n`) would let many overflow obligations in `collections` and `text` be proven. They are trusted claims about C, so they are left out until someone decides them.

## Found in round 4

19. **A counterexample gave a field a value its type has not**: `Counts { refuted: -1 }`, a cached verdict at node -1. The encoder states a field's range or refinement where the code reads the field, never for the whole value. A refutation that rests on a parameter with such parts is unknown now. The fix that would keep real refutations: the facts of every field reachable through records, stated once at the parameter.

20. **z3 passed 3 GB on one query** (`encode.write_header`, sequences) well inside its 2M units, and the guard killed the whole run. The solver runs under `-memory:1024` now; past it the obligation is unknown.

21. **`next build` with a `strata.proofs` beside the package hashes every definition the file names**: 30 s more on the compiler's own build (66 s against 37 s), for 11 checks left out. Hashes kept in module files would make it free.

22. **`requires` is checked on entry, by the callee** (SPEC.md 7.6 puts it at the call), so a `requires` proven at every call still runs: it is the largest group of proven checks, and none of them is left out yet. The same holds for the checks inside core (`List.item`, the integer operations in C).

23. **`Index.at` for `List` states no `requires`** while `item` stops the program out of range: inside `at` the index obligation is refuted (`at([], 0)`). Whether the trait's `at` takes the `requires`, or the check inside is the check 7.6 means, is not settled.

## Round 7

24. **Closed: 22.** A function has two entries: the one every call reaches by default checks its `requires` and its parameters' refinements, and `NAME$proven` checks neither. A static call whose obligations at its node (the callee's `requires`, its parameters' refinements, an index in range) are all proven calls the second. Calls through function values, trait values and bounds keep the first. The body is compiled twice only for a function that has both kinds of call.

25. **Closed: 21.** A build and `verify` take the hashes the module files hold; only a module read from text is hashed.

26. **A build reads each package's own `strata.proofs`** (core's, std's, the program's): run `next verify` in core's folder for the checks inside core to be left out of a program.

27. **`xs[i]` is two obligations now**: the refinement `0 <= key` of `at`'s parameter and its `requires key < self.len()` (shown as "index in range"), where it was one. The first can be refuted on its own, by a negative index.

28. **A parameter's refinement the encoder does not read** (a generic refined type, a default left out) is a blocked obligation at the call, so the call keeps its checks.

## Round 9

29. **A wall-clock limit can decide a verdict.** `solver.ask` runs z3 with `rlimit` (steps, the same on any machine) and with `-T:60` (seconds of wall time). An answer cut by the seconds is `Undecided { reason: "time limit" }`, so on a loaded machine a proof can become unknown. Seen once, cause not established: `check.sh invariants` wrote 0 invariants for `examples/fix/loops` while 14 heavy commands were queued (139 s), and 2 when run again (27 s and 38 s, one of them under load); `fix --invariants` prints no reason for a candidate it drops, so the run does not say whether the seconds cut it. To do: `fix --invariants --trace` names each dropped candidate's reason; the seconds become a stop for a runaway process that is reported as a failure of the run, never as unknown.

30. **A field's refinement is assumed at each read and checked only where the record is built.** `mut record.field = value` is neither an obligation in the walk nor a check in `lower`, so a refined field can hold a value outside its type after an assignment, and a proof that read the field would have assumed otherwise. A read of a field of a value the logic gives no fields (a list's `buffer`, a text's parts) takes the facts of the field's type without its refinements for that reason.

31. **`runtime.int_word` wrapped.** `strata_int_word` gave the low 64 bits of an `Int` from 2^63 to 2^64 - 1 as a negative word where its doc says it panics. It panics now, and `int_word` states `assumed ensures Int(it) == _value`.
