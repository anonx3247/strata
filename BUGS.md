# Bugs to fix

Bugs to fix in Strata, newest review 2026-11-27 at v0.5.0 (origin/main 5f039e07), found by reading the code; remove an entry in the PR that fixes it.

## Verification (soundness)

- [ ] **`mock Database` (a capability trait with a model) can't be generated.** Without models (as before) its contracts name `self.rows`, which `mock_method` refuses; letting `mock_of` hold the model for a capability trait gives `$mock_Database does not implement Database`, since `mock_of` leaves out the methods its `ensures` don't determine (`insert_row`'s is a `match`, `select_rows` has none). The mock needs, for a method left out, a generated result checked against its `ensures` with the models as its fields, and a new model value chosen to satisfy them. build-std_sqlite keeps its `Unreachable` stand-in until then.
  Where: compiler desugar `mock_of`, codegen `mock_method`. Source: orm-through-capability PR #737. Confidence: confirmed.

- [ ] **The solver ignores a record literal's field defaults.** `Query {}` with `limit: Option[Natural] = None`, and `Todo { project: p, title: "x" }` with `id: Int = 0`, leave the record's checks unproven; written out in full they are proven (std.orm's queries are written in full for this reason).
  Where: compiler.smt (record literals). Source: orm-through-capability PR #737. Confidence: likely (seen; a one-field reproduction still to write).

- [ ] **verify fuzzes an `impl`'s model and can't compile it.** In build-std_sqlite, `impl Database for Unreachable { model rows = no_rows(self) … }` gives `- Unreachable.rows skipped: it can't be compiled yet: error: can't compile the fuzzing of \`strata_verify_0_rows\`: no such function` (also with `model rows = Set[(String, KeyValue)] {}`). The case's verify step allows `skipped` until this is fixed.
  Where: compiler verify (fuzz-compile of models). Source: orm-through-capability PR #737. Confidence: confirmed.

- [ ] **A capability's model read as a field in a caller's contract is unknown.** In a user function taking `mut db: Database`, `ensures match it { Err(_) => db.rows == old db.rows, Ok(_) => true }` around `mut db.insert_row(s, [1])` is "not proven (values of the generic type `std.sqlite.Database` are not known)"; written `db.rows() == old db.rows()` it is proven. Inside the trait's default methods `self.rows` works.
  Where: compiler.smt (a model read on a trait-typed parameter). Source: orm-through-capability PR #737. Confidence: confirmed.

- [ ] **`extern c` results' `ensures it >= 0` are kept checks in a verified build.** `sqlite3_bind_parameter_count`'s and `sqlite3_column_count`'s (in `cli-a_transactions_insert_requires_its_rows`). `error_of`'s `% 256` isn't kept in that program.
  Where: compiler.codegen (kept checks of `extern c` results). Source: orm-through-capability PR #737. Confidence: confirmed.
- [ ] **An insert after `db.load` of the row it names is not proven inside a transaction.** `load`'s `ensures` names the table as `R.table().schema.table`, and `Table::table` (a derived function with a `comptime for`) is seen only through its contract, so it is not the `"project"` that `references_held` names. An `ensures it.schema.table == Self.table_name()` on `table` (or a static `table_name`) isn't compiled: codegen keeps it as a check and can't compile `comptime snake(Self.name ?? "")` there, nor `R.table_name()` in `Connection.load`. (The earlier "a value of an unexpected shape" for callers of `db.insert` no longer appears.)
  Where: compiler.smt (static calls of derived methods on a type parameter), compiler.codegen (kept checks with `comptime`). Source: orm-through-capability PR #737. Confidence: confirmed.

- [ ] **The prover names trait methods and models by the trait's short name.** `Db::n`, `Db::count` for both `a.Db` and `b.Db`; `method_contract`, `with_impl_contract` and `contract_label` take a method declared by "exactly one trait" by its short method name. Only `trait_invariants` reads traits by full name (`Methods.by_name`). A trait-typed parameter's method is "not modelled" even with one trait (`d.count()` with `d: a.Db`, or a root module's `Db`).
  Where: compiler.smt (`Trait::m` names, methods_of, method_contract). Source: full-names PR. Confidence: likely.

- [ ] **Compile-time values' keys read the header's code hashes.** `main.lib_hashes` keys a compile-time value by the code hashes the library files' headers give, not the definitions' own (`content_entries`); verify's keys take each definition's dependencies from its code too (`store.graph`) since PR verify-soundness-3.
  Not reproduced for a path dependency (verify-soundness-4): a dependency's module file whose header gives its old code hash still gave the new compile-time value, so a dependency's definitions aren't keyed this way; std's (`std_loading`) are, and a std file's header is stale only if the file was damaged.
  Where: main.lib_hashes. Source: review front-end; verify-soundness-2 PR. Confidence: possible.
- [ ] **A cached verdict can go stale when a callee's body changes a caller's errors.** A function's key holds its callees' interfaces only (`"interface " + e.interface` for any `fn` not in `run`). Some of a caller's errors depend on a callee's body.
  One such error: a generic function whose body calls a method on a type parameter (`T.empty()`, `calls_on_type`) can't be passed as a value, so a body change of the callee adds or removes an error of each caller that passes it. The callee's interface hash doesn't hold that, and `keys_of` sees only headers; the interface hash could (a change to `binary.interface_hash` re-encodes the repository).
  Where: compiler.checked.keys_of; main.loaded_check; check.type_errors_with (`on_type`, `calls_on_type`). Source: review checker. Confidence: likely.
- [ ] **Strings with code points past U+2FFFF are modelled wrongly.** Strings and regex classes are modelled only up to U+2FFFF, while the model calls itself exact, so code points above it are modelled wrongly.
  Where: smt.builtin (`chr`: `(=> (<= x 196607) (= c (str.from_code x)))`, `ord`: `str.to_code`), smt.max_char, std.regex.smt_ranges/max_smt_char; std.regex.smt_ranges, std.regex.max_smt_char; std.regex.smt_ranges, to_smt, smt_model. Source: review prover; review std. Confidence: likely.
- [ ] **Structural bounds modelled as closed records.** For `[T: { id: Int, .. }]`, `T` is inserted into `vc.types` as a record with only those fields, with the claim "`f` can only read them (it makes no value of `T` and compares none)".
  Where: smt.rows_as_records. Source: review prover. Confidence: possible.
- [ ] **Two transparency analyses with different rules.** `methods_of` sets `Methods.seen` from `smt.transparency`. Termination's encodings run with that. `verify` then replaces it with termination's `seen_through`. The two `cannot_fail` differ. smt's treats every trait method call as `ContractOnly`.
  Where: smt.transparency + smt.cannot_fail + smt.callee_seen vs termination.cannot_fail + termination.seen_through. Source: review prover. Confidence: sure.
- [ ] **Recursive calls in `spawn`/`scope`/`race`/`await`/`select`/`comptime` are not looked at.** The arm that recurses lists `Interp | IfExpr | Binary | Unary | ListExpr | TupleExpr | CtorExpr | FieldOf | IsExpr | Return | Try | MutExpr | Fallback`.
  Where: termination.struct_expr (the last arm, `_ => ()`). Source: review prover. Confidence: sure.
- [ ] **A `for` over an adapter of a value whose type termination can't read stays unknown.** `termination.expr_type` reads types from bindings in scope, calls of the program's functions, builtins whose overload the arguments' types settle, fields, tuples, lists, and `match`/`if` values whose branches agree. It reads no type from a block with statements, a lambda parameter without a written type, a builtin result whose overload or type arguments aren't settled (`get(d, k)` with `d` a `Dict` literal), or a `match` with a branch it can't type. 28 compiler/ functions are unknown this way (`codegen.builtin_call`'s `drop(args, 1)`, `smt.shape`'s `rc.fields ?? []`), 20 compiler/ and 2 std for a `for` over a value the encoder doesn't model (`check.union_conflicts`, `std.orm.Query.all`).
  Where: termination.expr_type, termination.source_of. Source: termination-modelling PR. Confidence: sure.
- [ ] **A method call on a receiver of unknown type reaches every type's own method of that name.** Sound but imprecise: `d.members.filter(..).map(..)` in std.json.tags_of reached `std.array.Array.map`; it is proven now only because `Array.map` is. The checker's resolution (`check.mark_method_calls`, #626) tags a call only as a trait's or "other", not with the receiver's type, so it can't narrow these.
  Where: termination.calls_in, termination.recv_head. Source: termination-modelling PR. Confidence: sure.
- [ ] **Mutual recursion always unknown; tree recursion not proven to terminate (known).** Recorded in ~/dev/strata-bench/STRATA-ISSUES.md ("Tree recursion isn't proven to terminate. 52 and 68 functions respectively are reported 'may not terminate'"). The code has no measure search for components larger than one.
  Where: termination.analyze_with (`Some(other) => Err("it is recursive through ...")`). Source: review prover; ledger V7. Confidence: sure.
- [ ] **`build` and `verify` may still disagree on what is proven.** STRATA-ISSUES.md (ob-verify): "`strata build` lists 35 clauses as 'not proven' that `strata verify` reports as proven". One cause fixed in PR verify-soundness-3: an `ensures`, `assert` or call's `requires` holding a lambda was named with its parameters typed by `verify` and untyped by codegen, so `build` kept it. Codegen still matches checks by their text (`codegen.proven`, `check_hit`); the 35 were not re-counted.
  Where: codegen.proven, codegen.proven_fn, main.proofs_lines, main.check_key. Source: review prover; ledger V22. Confidence: possible.
- [ ] **Refined fields of recursive types make the solver reject checks.** STRATA-ISSUES.md (sql arms): "the solver itself reported this as its own bug". Not reproduced 2026-11-28 with `type Expr = | Lit(Int where it >= 0) | Add { l: Expr, r: Expr, n: Int where it > 0 }` (proven); the sql arms' own type is still to try.
  Where: smt sorts / datatype declarations. Source: review prover; ledger V8, V9. Confidence: sure.
- [ ] **A literal in an arm that can't be taken fails a `where it` result refinement at compile time.** `fn h(v: Int) -> Bool where it { match Some(v) { Some(s) => s == v, None => false } }` is rejected: "refinement violated at compile time in the value `h` returns: false does not satisfy `Bool where it`". The `None => false` arm is never taken.
  Where: check (compile-time refinement of a function's result). Source: smt-datatypes. Confidence: sure (reproduced).
- [ ] **smt finds core.real by function name.** `real_record` takes a function for one of core.real's when its last name part starts with `real_` or it holds `Real.`, so a program's own `real_…` function reads `Real` as a record (REBUILD rule 12).
  Where: smt.real_record, smt.builtin_key. Source: smt-datatypes. Confidence: sure (by reading).
- [ ] **An implementation's `requires` stronger than its trait's isn't reported on the `impl`.** `impl Div for Int` requires `other != 0`, which `Div.div` doesn't. A call through a bound is unknown for it (`smt.impl_requires`), but the `impl` itself is not flagged. `lint` sees one definition at a time, and core's and std's traits aren't among a program's own definitions; `verify` builds an implementation's method with the trait's `requires` then its own (`main.generic_method_decl`), so it could be a note on that method's verdict, or an obligation that the trait's `requires` imply the implementation's (core's `Div`/`Rem` for `Int` would then be reported).
  Where: smt.impl_requires; core.ops impl Div/Rem for Int. Source: PR runtime-memory-safety; verify-soundness-2 PR. Confidence: sure.
- [ ] **A selector of several core names finds only the first.** `strata --file core verify 'core.gen.shift_out,core.float.two_to'` says "`core.float.two_to` names no definition and no module"; each name alone is found.
  Where: the verify selector (main). Source: smt-datatypes. Confidence: sure (reproduced).
- [ ] **`verify` loses the value under `x!` for capability or trait calls in std.** When `x` is a call on a capability or a trait inside std, the facts about `x!` are lost.
  Where: verify. Source: ledger V3 (#574). Confidence: likely.
- [ ] **`len(s) == 0` doesn't make a set empty.** Set size is not tied to members, which gave a false counterexample.
  Where: smt (sets). Source: ledger V10. Confidence: likely.
- [ ] **Callees in other modules are not analysed for termination in a by-name run.** A verify run naming some functions sees their callees in other modules only through their contracts.
  Where: verify (by name). Source: ledger V12. Confidence: possible.
- [ ] **The std termination cache keeps old findings after an edit.** The cache is keyed by name and binary, so std edited without a rebuild keeps stale findings for the changed function.
  Where: termination cache. Source: ledger V31. Confidence: likely.
- [ ] **Float fields compared as reflexive datatype terms.** A record with a `Float` field is a datatype term over an uninterpreted `Float` sort. `p == p` is `"true"` and `(= p p)` holds. If run-time equality compares floats IEEE-wise, a NaN field makes `p == p` false.
  Where: smt.sort_type (`"Float" | "_" => Some(opaque_sort(...))`), smt.eq (`VData` with `x == y` gives `"true"`, else `(= x y)`). Source: review prover. Confidence: possible.
- [ ] **Scratch files and job dedup keyed by a 64-bit polynomial hash.** `h = h * 131 + byte`, wrapping at 64 bits. Two different scripts with the same hash share one `.smt2` path and one `.out` file, and `run_scripts` runs only the first.
  Where: smt.text_hash, smt.run_script, smt.run_scripts (non-pooled path, `seen` by `text_hash(flags + script)`). Source: review prover. Confidence: sure.
- [ ] **`cannot_fail` accepts calls of non-`Var` callees and doesn't look at `let` annotations.** `Call { callee: FieldOf … }` (a stored function) passes as "cannot fail". A `let x: Nat = e` (a run-time check when not proven) isn't considered. Such functions become transparent and are seen through as total.
  Where: termination.cannot_fail (`_ => true`), smt.cannot_fail (`_ => SeeThrough`). Source: review prover. Confidence: possible.
- [ ] **Loops stepping an `I64` counter are reported "may not terminate" unless the counter's lower bound is shown.** The bound `inner - j` of an `I64` counter wraps when `j` may be negative, so it is shown to go down only with `j >= 0` in the condition or an invariant (`std.array.gather` needed `invariant j >= 0`). Nothing derives that bound from the counter starting at 0 and only going up.
  Where: termination. Source: ledger V6. Confidence: likely.
- [ ] **A function returning `Set[TaskId]` isn't seen through.** `list_set` doesn't restate the elements' refinements.
  Where: smt. Source: ledger V11. Confidence: likely.
- [ ] **Refined records pushed to a list in a loop are not proven element by element.** Fixed by #612 only for types holding a `Real`.
  Where: smt. Source: ledger V13 (#612). Confidence: likely.
- [ ] **`old` inside a trait `ensures` lambda makes the method "skipped".** The method is not verified.
  Where: verify. Source: ledger V14 (#529). Confidence: likely.
- [ ] **`verify` reports an insert naming a missing row as "not proven" instead of refuted.** `sqlite.memory()` doesn't carry its empty model through `create`; a `delete` of a referenced row is refused only at run time.
  Where: std.sqlite models. Source: ledger V27. Confidence: likely.
- [ ] **A refinement evaluated where a value is made makes no obligation for the checks inside it, unless its type is in a signature.** The checks inside a refinement nested in a parameter's, result's or `let` annotation's type are obligations (at any depth: elements, fields, payloads, union members, function types). A type met only where a value is built in a body (`Box { h: xs }` with `Box` in no signature) has its refinement checked there, and the checks inside it are neither proven nor reported.
  Where: smt.own_parts (called from smt.function and smt.annotated), smt.check_type_at (refinements evaluated through `pred`). Source: nested-refinements PR. Confidence: sure.
- [ ] **A contract's function value passed to `find` leaves its checks unknown.** In a function's own contract, the checks of a function value passed to `map`, `filter`, `count`, `fold` or a function of the program are obligations for any element or argument. `find` applies its function itself, at a nested level, so it reports one unknown obligation, "the checks inside `…`". `fold`'s accumulator is an unknown value, so checks on it are unknown.
  Where: smt.builtin (`find`), smt.call_exprs (the `find` exception), smt.fn_arg_run (`fold`). Source: nested-refinements PR. Confidence: sure.
- [ ] **A bound trait's methods in another module are not modelled.** A call of one is "`get` is not modelled", so an impl's or method's bound can't change a verdict the prover reaches.
  Where: smt (methods of a bound's trait). Source: PR #629. Confidence: likely.
- [ ] **The fuzzer builds values of std types that break their own invariants.** Fuzzing a function taking a record with a `std.collections.SortedSet` field gave `SortedSet { root: Leaf, size: -325 }` and `SortedSet { root: Node { key: 1000, .. }, size: 484 }`: a size that is negative or doesn't count the tree. A failure found on such an input may be one no caller can reach.
  Where: the fuzzer's value generation for std types (main fuzz drivers / codegen `--fuzz-text`). Source: verify-crashes PR. Confidence: sure of the inputs, possible of a false counterexample.
- [ ] **A function value applied by a builtin isn't checked against its parameters' types.** `xs.map(f)` with `xs: List[Int]` and `f: (Natural) -> Natural` checks; a call `f(x)` checks `x` against `Natural` (smt.call_value), but `map`, `filter`, `fold` and the rest apply `f` to elements with no such check, so `verify` finds `map(f)` over a negative element only by running it (a lambda given for `f` is checked on valid arguments only, smt.function_arguments).
  Where: check (argument types of a function value given to a builtin), smt.fn_arg_run and the builtins applying function values. Source: verify-soundness-4. Confidence: sure (reproduced).
- [ ] **`verify` of a small loop over a dict goes past 300 s.** `fn add(d: Dict[Id, Int], tasks: List[Task]) -> Dict[Id, Int] ensures all(tasks, t -> known(it, t.id))` with a `for t in tasks { mut out.insert(t.id, t.n) }` body (`Id = String where len(it) > 0`, `known` a `contains`) didn't finish in 300 s.
  Where: verify (loop invariant search or the solver on dict facts). Source: verify-soundness-4. Confidence: sure (seen once, under load).
- [ ] **Per-position facts aren't made where a nested element or a slice's set needs them.** By default a fact about every element is stated at the positions the code takes (`all_of`); `ms[k].content[j] > 0` from `all(1..len(it), i -> all(it[i].content, c -> c > 0))`, and `done == set(ks[..i])` kept by a loop, "need a lemma" and are fuzzed. Under `STRATA_QUANTIFIERS=forall` both are proven. The cases check both modes.
  The same at more places (old IDEAS.md, "Facts about every element, per instance"): With `all` facts and sets made of lists stated at the elements and keys the code reads (smt `all_of`, `list_set`), 16 functions proven with `STRATA_QUANTIFIERS=forall` are reported as needing a lemma. Equality of sets made of lists, where z3 compares at a key no term names (examples/tasks `memory.ids_none`, `id_set_step`, `ids_step`, `got_step`, `done_step`, `frame_ids`, `frame_got`, `outside_ids`, `outside_done`); an `all` over a dict's entries whose element fact is an `any` (`memory.listed_push`: `all(table.items(), (id, _) -> order.contains(id))`; the `any`'s witness as a function of the position, taken where the fact is applied, is made for lists only: smt `every`, `take_witnesses`); facts over slices and sets of ids through `with` and `unique` (`memory.some_new_here`, `some_new_kept`, `settled_insert`, `unlocked_insert`, `locked_insert`, `unique_push`), instances not traced. Also `cli-smt_proves_nested_quantifiers`'s `two_calls`, `reply`, `reply_last`, `prefix` need a lemma by default (proven with `STRATA_QUANTIFIERS=forall`): the input's fact at the result's witness (another range's element), and the inner `any`'s witness inside a named `all` fact (a skolem no goal instance reaches). Branch `quantifier-instances` made both and pushed the queries to the 2M budget (congruences over `Message`s with list fields).
  Where: smt.all_of, smt.forall_positions; tests/cases/cli-lists_are_known_by_position, cli-assert_by_proves_from_its_steps_alone. Source: quantifier-instances PR (#677; `zeroed` was proven at d7db1ada); `inner` gave up from contract-obligations (#656). Confidence: sure.
- [ ] **A generic callee's type arguments come only from a `let` annotation.** `mut q := empty_queue(policy)` stays at the generic sort for the prover; `mut q: Queue[T] := …` doesn't.
  Where: smt (type arguments of a generic call). Source: old IDEAS.md (1799da47), "Open questions" and "A script the solver rejects". Confidence: not rechecked.
- [ ] **A loop doesn't carry facts about a dict's values or a list's set.** `frequencies`' loop doesn't carry "every count is Positive" (a dict's values through a loop) nor `set(ws)` facts.
  Where: smt (loop invariants over dicts and sets). Source: old IDEAS.md, "Open questions". Confidence: not rechecked.
- [ ] **verify can't fuzz-compile the functions derive CommandLine makes.** `strata verify` in examples/wc: `- std.cli.value.for.Options.21 skipped: it can't be compiled yet: error: can't compile the fuzzing of \`std.cli.placeholder.for.Options.8\`: no such function; …`, 18 such errors, one per derived function it calls. The same message as "verify fuzzes an `impl`'s model and can't compile it" above. (The old line, an open `?unreachable` hole in `std.cli.value.for.Options`, is gone: `strata check` in examples/wc reports 0 open holes.)
  Where: compiler verify (fuzz-compile of derived functions). Source: old IDEAS.md, "Open questions"; rechecked 2026-11-30 with v0.5.5. Confidence: confirmed.
- [ ] **`excluding` with `List` keys of a generic key type, and `unique(xs + [x])`, aren't modelled.**
  Where: smt (written proofs' helpers). Source: old IDEAS.md, "Written proofs". Confidence: not rechecked.
- [ ] **Termination's and the invariant search's rejected queries count as not proven, with no message.** A script the solver rejects there is reported as not proven, and the solver's error isn't shown.
  Where: termination, smt.infer_invariants (rejected scripts). Source: old IDEAS.md, "A script the solver rejects". Confidence: not rechecked.
- [ ] **A `for`'s whole-list `ensures` isn't proven.** `ensures it == xs.map(x -> x * 2)` on a `for` that pushes `x * 2`: "not proven: … possible counterexample: xs = [] (depends on comparing lists (their elements are equal only where taken)) … after `for`, no invariant bounds `out`" (rechecked). Counting through `filter`, and `ensures` that call functions leaving a `for` unindexed (query size): not rechecked.
  Where: smt (list models, `for` loops). Source: old IDEAS.md, "A for keeps its ensures"; rechecked 2026-11-30 with v0.5.5. Confidence: confirmed for the first.
- [ ] **Table models: a model named `keys`, sets of lists, nesting depth, a concrete `Connection`'s empty model.** A trait model named `keys` is read as the builtin; the solver has no sets of `List`s nor of unions holding `Float`; contracts nest only 4 deep; a concrete `Connection` doesn't carry its empty model through `create` and inserts. (An insert of a missing row and `delete`/`all` found by short name are entries above.)
  Where: smt (models, sets of compound values). Source: old IDEAS.md, "Keys of tables". Confidence: not rechecked.
- [ ] **A caller relying on a shared law's model across calls gets "not proven", with no counterexample.**
  Where: smt (models across calls). Source: old IDEAS.md, "Shared laws". Confidence: not rechecked.
- [ ] **Generic traits have no mocks, and std's traits have no models when a program is desugared without std.**
  Where: desugar (mock_of, trait models). Source: old IDEAS.md, "Trait models". Confidence: not rechecked.
- [ ] **Mutually recursive helpers in contracts aren't seen through.**
  Where: smt (helpers as SMT definitions). Source: old IDEAS.md, "Helpers in contracts as SMT definitions". Confidence: not rechecked.
- [ ] **Nested quantifiers: a witness moved by a concatenation in front (`a + b`) isn't found.** `drop_first` is neither proven nor refuted; helper calls in a body (not a contract) are known by their contract only.
  Where: smt (witnesses of nested quantifiers). Source: old IDEAS.md, "Nested quantifiers by polarity". Confidence: not rechecked.
- [ ] **A dict's `keys` and `values` are known by length only, and `map_values` isn't modelled.** `keys`, `values`, `items` and `to_list` of a dict make a list of its length whose elements are untracked; smt has no case for `map_values`. A dict nested in a datatype isn't shown in a counterexample (not rechecked).
  Where: smt.builtin (`keys`/`values`/`items`/`to_list`: `new_list(…, Untracked)`). Source: old IDEAS.md, "Dicts and sets in the solver"; rechecked by reading smt. Confidence: sure for the first two.
- [ ] **String functions unknown to the prover.** `to_upper`, `to_lower`, `is_alpha`, `split`, `lines`, `repeat` and a string's `reversed` aren't modelled; `trim` is, by its length bound only.
  Where: smt.builtin (no case for them; `reverse` only for lists). Source: old IDEAS.md, "Verification: SMT"; rechecked by reading smt. Confidence: sure.
- [ ] **A lambda's call of another recursive helper is seen through at each element.**
  Where: termination, smt (helpers called from a lambda). Source: old IDEAS.md, "Termination and helpers". Confidence: not rechecked.
- [ ] **A user's own `it.next()` loop over an iterator isn't shown to end.**
  Where: termination (loops calling `next`). Source: old IDEAS.md, "Iterators and FiniteIterator". Confidence: not rechecked.
- [ ] **Nested quantified facts with strings time out; `lex.lex`'s and `main.verify_file`'s invariant searches pass the 2M budget.** (A non-empty list is shown as a counterexample now: `input: [3, 0, 0]`, found by the solver.)
  Where: smt.infer_invariants. Source: old IDEAS.md, "Loops and invariants"; the counterexample part rechecked 2026-11-30 with v0.5.5. Confidence: not rechecked for the rest.
- [ ] **A refinement calling a function with a `requires` is evaluated without the call site's path condition.**
  Where: smt (refinements checked where values are made). Source: old IDEAS.md, "Values made as they are read". Confidence: not rechecked.
- [ ] **Values don't keep their facts through loops and `mut` calls.** They are refreshed to their type's guarantees.
  Where: smt (datatype values across loops and `mut` calls). Source: old IDEAS.md, "Values as SMT datatypes". Confidence: not rechecked.
- [ ] **No obligation per `match` arm that it can match.** Arms the checker can't see are unreachable aren't reported.
  Where: smt (match coverage). Source: old IDEAS.md, "Match coverage with the SMT solver". Confidence: not rechecked.
- [ ] **Floats in the prover: what was left.** In order: cheaper bound checks at unproven calls (a magnitude kept with the array, set by the constructors and operations, so `within` is O(1)); asymmetric bounds (`mul` of 1e200 and 1e-200); exact facts where proofs need them (integer-valued results, or the FP theory for one small query); the fuzz JIT of a large module (std.array's verify).
  Where: smt (floats). Source: old IDEAS.md, "Floats in the prover", its "Left, in order" (git show 1799da47:IDEAS.md). Confidence: not rechecked.
- [ ] **The prover writes a query that mixes sorts for a record field of a sized type.** `binary.encode_module_kept`'s `e.offset + e.size`: "the prover wrote a query that mixes sorts" (`Int` and `U32`); the function is fuzzed.
  Where: smt (sized integer fields). Source: REBUILD.md, "The format trials as recorded in the lab" (stable ids, found, not fixed). Confidence: not rechecked.
- [ ] **`cli-smt_proves_nested_quantifiers`' `stray` is found by the fuzzer before the solver.** The case accepts either; not looked into.
  Where: smt, verify's order of solver and fuzzer. Source: REBUILD.md, "The format trials as recorded in the lab". Confidence: not rechecked.

## Type checker

- [ ] **The built-in types can't be defined in the root module.** `Int`, `Float`, `Bool`, `String`, `List`, `Dict`, `Set`, `Tuple` and the sized integers `I8` … `U64` (core.types' `builtin type`s) are named bare everywhere, inside the compiler too (about 1000 places: `check.lower`, codegen's layouts, smt's sorts, std's `Type.path`), and literals and conversions make them (`[1]`, `"a"`, `Set { .. }`, `to_i8`). The root module's `type List` is refused ("`List` is a built-in type (pick another name)"); before the core-types-by-path-2 PR a root `type I8` was accepted and crashed where it met a sized integer. Another module's own `List` works (qualified, `shelf.List`; core's written `types.List` there). Keying them by a path (`core.types.List`) would mean the same full-path change as `Option`'s across every pass and every message.
  Where: compiler.check.builtin_types, definition_errors. Source: core-types-by-path-2 PR. Confidence: sure.
- [ ] **A root module's own `Some`, `None`, `Ok` or `Err` variant is taken for core's in handlers.** The parser stores `x?`, `x!`, `x ?? v` as a `match` on `Some`/`None`/`Ok`/`Err` written short (`sugar.handler_match`), and `sugar.handler_of` reads a `match` on either core's short or full name (`core.types.Ok`) as a handler. A root module defining its own `type Option[T] = Some(T) | None` shadows core's variants, so its `x?` is resolved to its own `Some`/`None`, and a `match` on its own `Ok`/`Err` is shown and checked as `x!`.
  Where: compiler.sugar (handler_match, handler_of), parse. Source: core-types-by-path-2 PR. Confidence: likely (read, not reproduced).
- [ ] **A sum's variant named like one of core's is core's.** `resolve` turns `type Outcome = Ok(Int) | Fail` into a union with core's `Ok` as a member (`core.types_and_variants`, by short name), unless every variant is core's and the type is named like core's; a program can't have a positional variant `Ok`, `Some` of its own.
  Where: compiler.resolve (the union rewrite around `types_and_variants`). Source: core-types-by-path-2 PR. Confidence: sure (read).
- [ ] **A refinement fault names core's refined type bare even where it is shadowed.** Faults and the compile-time refinement errors made from them (`main.literal_errors`) write `does not satisfy `Natural`` through codegen's `shown_name`, which drops `core.types.`; a module with its own `Natural` would read `types.Natural` in `check`'s other messages.
  Where: compiler.codegen.fail_unless, shown_name; main.literal_errors. Source: core-types-by-path-2 PR. Confidence: sure.
- [ ] **std.ffi recognises core's types by a `Type`'s short name.** `std.ffi`'s C, Rust and TypeScript mappings match `t.name` (`Some("Option")`, `"Int"`, `"String"`, `"Result"`, 33 places), so a program's own record `Option` crossing to Rust or TypeScript is taken for core's. std.json, std.toml, std.orm and std.agent match `Type.path` (core-types-by-path-2 PR).
  Where: std.ffi. Source: core-types-by-path-2 PR. Confidence: likely (read).
- [ ] **std.python's and the passes' JSON forms know types by short name.** `capabilities.python_errors` has the types with a JSON form "by short name" (`Int`, `Option`, `Json` impls by `short(i.trait_name)`), as stored; a program's own `Option` record passes as core's.
  Where: compiler.capabilities.python_errors. Source: core-types-by-path-2 PR. Confidence: likely (read).
- [ ] **A desugared `impl`'s name spells core's trait by its full path.** `desugar.decl_name` of `impl Add for Int` is `impl core.ops.Add for Int` once `builtins.core_named` has run (stored, it is `impl Add for Int` unless the root module has its own `Add`). `store.graph` names definitions by their stored form now; any other pass that keys stored data by the name of a desugared `impl` would miss it.
  Where: compiler.desugar.decl_name and its callers on desugared definitions. Source: core-types-by-path PR. Confidence: possible.
- [ ] **A call through a trait's name doesn't compile.** `Add.add(a, b)`, `Adds.add(a, b)` for any trait: `run` and `build` say "not compiled yet: the constructor `Adds`"; `a.add(b)` works.
  Where: compiler.codegen (a `MethodCall` on a trait's name). Source: core-types-by-path PR. Confidence: sure (reproduced on main).
- [ ] **Three compiler modules' `--proofs` views don't parse.** `view variance --proofs` writes a desugared index's local, `$index_0 := u.param; out[$index_0] = …`, and `edit` refuses `$` (`compiler.tree`, `locate`, `variance`; the same on main).
  Where: compiler.text (printing a stored `$index_k` local), views. Source: core-types-by-path PR. Confidence: sure.
- [ ] **`view` rewraps a long doc line, so its first round trip changes the definition.** A stored `///` line past the width is written as two; edited back it is stored as two (std.json, std.http, std.agent and 13 compiler modules were re-stored so in the core-types-by-path PR); the second round trip changes nothing.
  Where: compiler.text (doc wrapping), edit. Source: core-types-by-path PR. Confidence: sure.
- [ ] **Other passes still label errors by short name.** `decl_type_errors` labels with the full name and `main.qualified` keeps a name already qualified, but `declarations`, `expression_errors_in`, `definition_errors`, `contract_errors_in`, the capability and noalloc passes label with the short name, which `main.qualified` gives the first module defining it.
  Where: compiler.declarations, compiler.check (the passes `main.check_errors_in` joins), main.qualified. Source: full-names PR. Confidence: likely.
- [ ] **A bound with type arguments met through a supertrait or a blanket `impl` is unknown.** `bound_args_met` reads the arguments from the type's own `impl` of the trait or a type parameter's bound on that trait; reached any other way, the call is "could not work out whether `X` implements `Tr[A]`".
  Where: compiler.check.implemented_args. Source: full-names PR. Confidence: sure.
- [ ] **Patterns and union members are matched by short name.** `binding`, `cover_of`, `member_for` and `covers` compare `last_part` of constructor and member names, so a variant or member named like another module's can be taken for it.
  Where: compiler.check.binding, cover_of, member_for, covers. Source: full-names PR. Confidence: possible.

- [ ] **Union arms are told apart by head only in coverage.** In `match x { Option[Int] => …, Option[Float] => … }` on an `Option[Int] | Option[Float]`, the second arm is "unreachable: the arms above already cover it".
  Where: check.check_coverage (union members by head). Source: codegen-wrong-values PR. Confidence: likely.
- [ ] **A concrete value isn't taken as a trait value in `+` and `==`.** With `xs: List[Out]`, `xs + [Tally { n: 7 }]` gives "`+` operands: expected `List[Out]`, found `List[Tally]`"; with `one: Shape`, `one == Square { side: 1.0 }` gives "`==` operands: expected `Shape`, found `Square`". A `let` with the trait type takes both. Codegen builds the original forms, but `one == Square { side: 1.0 }` gave `false` (the golden recorded it), where `one == same` with `let same: Shape = Square { side: 1.0 }` gives `true`. `codegen-constructs` (trait_places) and `codegen-programs-4` (methods_and_traits) go through a `let` until this is fixed.
  Where: compiler.check, binary operators' operand types (no wanted type from the other operand). Source: build-fails-on-errors PR. Confidence: sure.
- [ ] **Integer patterns at or past 2^62 are called unreachable.** `check.int_max()` is `4611686018427387903` and `int_min()` its negation: the ranges `check_coverage` works with end there, so `match n { 4611686018427387904 => …, _ => … }` gives "unreachable match arm `4611686018427387904`: the arms above already cover it", though `Int` has no bound. `build-bigint` builds with `--ignore-check-errors` until this is fixed.
  Where: compiler.check.int_max/int_min, ints_not, cover_of (`ast.IntPat(n) => CInts([(n, n)])`), check_coverage; codegen has its own pair. Source: build-fails-on-errors PR. Confidence: sure.
- [ ] **In std.array, a decimal literal beside `max` or `min` called as a function is a `Real`.** `max(k, 1.0)` and `min(k, 1.0)` with `k: Float`, in a function of std.array, give the literal the type `Real`, so smt reads it as an unknown value ("a value of an unexpected shape"). The same function in std.time, or in a `--file` program with types that have methods `max` and `min`, types it as a `Float`; `k.max(1.0)` is a `Float` in std.array too. std.array's three array types have methods `max` and `min`, and `Array.scale` keeps `float(1)` for this reason.
  Where: not found; to look at: check.infer_call (the built-in branch), check.dec_unmarked (a literal with no recorded type becomes a `Real`). Source: nested-refinements PR. Confidence: sure of the behaviour, not of the place.
- [ ] **The type tables are rebuilt by nine entry points, and they disagree.** `type_errors_with` builds `types_of(code + all)` and `with_code(Methods { ..methods_of(all), local, own_traits, noallocs }, methods_of(code))`.
  Where: compiler.check.type_errors_with, instantiated, typed, lambdas_typed, holes_of, mark_field_reads, own_methods_resolved, spreads_resolved, field_typing. Source: review checker. Confidence: sure.
- [ ] **Trait obligations are not tracked in packages.** `ast.TraitDef(t) => if d.module == "" { own_traits.insert }`, with the comment "In a package, names are qualified in ways the obligations don't follow." In a package, `own_trait_of` always gives `None`, so a trait method used as a function (`price(x)`, `xs.map(price)`) is `TAny`, and `true.price()` makes no obligation.
  Where: compiler.check.type_errors_with (`own_traits`), own_trait_of, trait_fn_of. Source: review checker. Confidence: sure.
- [ ] **Generic impls whose parameter names differ from the type's are ignored.** `usable := get(types.named, q) ?? ["?"] == im.type_params && (len(im.type_params) == 0 || own_params)`. For `type Box[T]` with `impl[U] Box[U]`, or a specialised `impl Show for Box[Int]`, `usable` is false, so the methods never enter `of`, `self_methods` or `mut_self`.
  Where: compiler.check.methods_of (`usable`). Source: review checker. Confidence: sure.
- [ ] **Float coverage ignores NaN.** The atoms are intervals from -inf to +inf and points between them. No atom stands for NaN (the file has no mention of NaN). `match x { x where x < 0.0 => …, x where x >= 0.0 => … }` is judged exhaustive, but NaN fails both comparisons and reaches `no match arm`.
  Where: compiler.check.atoms (TFloat), sample, real_holds. Source: review checker. Confidence: likely.
- [ ] **Known: a match on a value the checker doesn't type is covered by no one.** A method of a std type the checker doesn't see (`SortedDict.get`) or a built-in method it doesn't type (`xs.first()`) gives `TAny`, and `coverage_checked` skips `TAny`: `match xs.first() { Some(x) => x }` passes `check`, and `verify` skips the function ("not covered by compiler/smt yet: the method `first`").
  Where: compiler.check.coverage_checked, infer_method. Source: review checker; ledger C20. Confidence: sure.
- [ ] **Known: a generic `List` overload and a `String` overload let a call that fits neither pass.** IDEAS.md line ~2535: "`xs["a"]` on a `List[Int]` … fixed on branch `std-math`, #573, not on main". Assumed still present at v0.5.0.
  Where: compiler.check.builtin_call / fitting_builtins. Source: review checker; ledger C2 (fixed only on unmerged #573). Confidence: sure.
- [ ] **Known: core is never type-checked.** IDEAS.md line ~2558: "`strata --file core check` only decodes core's files; it never type-checks core's code". Not claimed fixed.
  Where: main / check entry for `--file core`. Source: review checker; ledger C18. Confidence: sure.
- [ ] **`noalloc` trusts every receiver it can't type.** `TList(_) | TAny | TVar(_) => ()` for loops, `TAny` for method receivers, and `_ => None` for arithmetic.
  Where: compiler.check.noalloc_typed, allocating_arith. Source: review checker. Confidence: sure.
- [ ] **A `T: Json` bound on a generated call is not checked.** Calls of `std.python.argument[T: Json]` pass with types that are not `Json`.
  Where: checker (trait bounds). Source: ledger C4 (#495). Confidence: likely.
- [ ] **A type nothing fixes stays `_`, and `==`/hashing skip it.** A `_` part of a value is compared as `true`; there is no error for a value with a `_` part that is made.
  Where: checker / codegen. Source: ledger C16 (#563, #565 partial). Confidence: likely.
- [ ] **Names of builtins break models and methods.** A trait model named `keys` is never read through the model; a user `fn insert` breaks `mut self.all.insert(..)` in an impl; `Set[KeyValue] {}` (a set of a union) doesn't type-check.
  Where: checker. Source: ledger C19. Confidence: likely.
- [ ] **A `comptime` parameter is `TAny`.** `fn_inferred` gives it `TAny` ("worked on while compiling: not modelled"), so a union asked for of it passes unchecked. Three comparisons in std: `std.orm.key_value` (twice) and `impl std.sqlite.Sql for Option[T]`, the last of the 18 that #628 let through as unknown. Typing it needs dependent parameters: `comptime t: Type` typed as its declared type, `x: t` as an opaque type named by `t`, `match comptime t { Int => … }` arms substituting the arm's type for `t` in the environment (`Option[y]` binding `y` as a type parameter), and a call instantiating `t` in the later parameters' types with the type its argument names (`key_value(y, v)`).
  Where: compiler.check.fn_inferred (`p.compile_time`). Source: checker-narrowing. Confidence: sure.
- [ ] **A coverage message names a list of functions `_`.** `match xs { Some(_) => 1, None => 0 }` on a `List[(Int) -> Int]` reports "non-exhaustive match on `_`: `[]` is not covered" (and both arms unreachable) besides the pattern errors.
  Where: compiler.check.cover_of / check_coverage (the scrutinee's type text). Source: checker-silent. Confidence: sure.
- [ ] **The "can't be passed as a value" rule only sees generic functions among `decls`.** `on_type` is built from `decls` only. A generic function in `lib` that calls `T.empty()` and is passed as a value is never reported. That includes a definition of the same package that the check cache (main.loaded_check) put in `lib` because it was already checked.
  Where: compiler.check.type_errors_with (`on_type`). Source: review checker. Confidence: sure.
- [ ] **Known: a non-exhaustive error is reported against the wrong function on a rejected edit.** IDEAS.md "Known gaps" (line ~2532): "On a rejected edit, non-exhaustive-match errors are reported against the wrong functions (e.g. `lint.refined_by` …)". No PR claims a fix.
  Where: compiler.exhaustive / main error labelling. Source: review checker; ledger C11. Confidence: sure.
- [ ] **Known: what is left of a mixed union isn't narrowed after its variants are matched.** IDEAS.md "Known gaps" line ~2529 (std-net). Not claimed fixed.
  Where: compiler.check.arm_members / arm_variants. Source: review checker; ledger C9. Confidence: sure.
- [ ] **Known: `List[B[M]] =>` refused for a local generic record.** IDEAS.md line ~2530 (std-pages): "unknown constructor `M` in pattern". Not claimed fixed.
  Where: compiler.check.cover_of / declarations.pattern_errors. Source: review checker; ledger C10. Confidence: sure.
- [ ] **`unused.members` types field reads with the second, weaker inference.** `field_typing` builds `types_of(all)` and `methods_of(all)` with no core code traits (see the table finding), so more receivers are `TAny`. That counts as "read of every record" (`None => true`): conservative.
  Where: compiler.unused.members, check.field_typing / field_reads. Source: review checker. Confidence: sure.
- [ ] **The lint rewrite renames `it` by substitution.** A refinement conjunct that holds a lambda with its own `it`, or that names a variable called like the parameter, would be captured or renamed wrongly when it is moved into a `requires`.
  Where: compiler.lint.fn_shapes (`renamed(c, "it", p.name)`). Source: review checker. Confidence: possible.
- [ ] **Some errors are missed once an import fails.** compiler/'s checker misses errors such as `unknown constructor in pattern` after a failed import.
  Where: checker. Source: ledger C7. Confidence: likely.
- [ ] **`check` of a `--file` program doesn't type `s.graphemes()`.** std's impl is not in the tables there.
  Where: checker (file mode). Source: ledger C17 (#453). Confidence: likely.
- [ ] **A match the syntax check can't type is found only by `verify`.** `match p.op` errors surface only in `verify`.
  Where: checker. Source: ledger C21 (#416). Confidence: likely.
- [ ] **`build --no-verify` prints no warnings.** Warnings are lost when verification is skipped.
  Where: build. Source: ledger C24 (#459). Confidence: possible.
- [ ] **A union of type parameters given a union before they are fixed is refused.** `fn same[T, E](v: T | E, t: T, e: E)` called as `same(x, 0, "")` with `x: Int | String` is "a value of `Int` fits more than one member of `_ | _`": the arguments are checked in order, and when `v` is, `T` and `E` are still open. With `v` last it checks.
  Where: check.members_fit / open_member (arguments unified in order in the call's inference). Source: generic-unions PR. Confidence: sure.
- [ ] **`fits` compares nested types without fuel.** After its `TFn` arm, `fits` recurses with no fuel. `unify`'s fuel is reached only on speculative paths (overload search, joins), whose error is dropped.
  Where: check.fits, check.unify. Source: PR #628. Confidence: likely.
- [ ] **A record's fields have no `pub` of their own.** Outside its module, a `pub` record shows every field and a private record none.
  Where: check.closed_fields, check.Types.private. Source: PR #649. Confidence: sure.

- [ ] **A lambda given to `map`, `filter` or `fold` inside a `scope` may spawn.** The `scope` rule treats those calls' lambdas as run before the call returns (comprehensions are made of them), which holds for a list. On an iterator, `map` is lazy: `scope { it.map(x -> spawn f(x)) }` returned from the scope would start tasks later. A user function named `map` gets the same pass.
  Where: compiler.capabilities.walk (the `Call` arm). Source: checker-holes-2. Confidence: sure.
- [ ] **`useful` calls an arm reachable past depth 12.** `missing` now goes to depth 200 and reports a match nested deeper than that as too deep to decide; `useful` still answers "useful" past 12, so an unreachable arm that deep is not reported.
  Where: compiler.check.useful. Source: checker-holes-2. Confidence: sure.
- [ ] **Methods of an inherent `impl` that are never called aren't reported.** `impl Shelf { fn never_called(self) -> Int { 3 } }` in a script gives no warning, while an unused function does (`` `takes` is never used``).
  Where: unused (methods of inherent impls). Source: old IDEAS.md, "Unused definitions"; rechecked 2026-11-30 with v0.5.5. Confidence: confirmed.
- [ ] **An integer literal in a `Set {}` or `Dict {}` literal given to a typed parameter stays an `Int`.** `takes(Set { 1 })` with `fn takes(s: Set[U8])`: "call to `takes`, argument 1: expected `Set[U8]`, found `Set[Int]`".
  Where: check (expected types into collection literals). Source: old IDEAS.md, "Integers and floats"; rechecked 2026-11-30 with v0.5.5. Confidence: confirmed.
- [ ] **Narrowing by a proven `ensures`: a field read of a variable bound from an undecided call is an error, and a trait's default method isn't narrowed.** (A match on a method the checker doesn't type is the "Known:" entry above.)
  Where: check (narrowing of results). Source: old IDEAS.md, "Proven ensures narrow the result". Confidence: not rechecked.
- [ ] **List length conditions in unions are only "empty" or "not empty".**
  Where: check (variants as types). Source: old IDEAS.md, "Unions, variants as types". Confidence: not rechecked.
- [ ] **An operator call of two literals is an `Int` where a builtin wants an `I64`.** In the runtime's own check (`main.core_rt_text`), `raw_alloc(1024 * 24)` is refused; a plain function's argument is fine. core.rt writes `raw_alloc(24576)`.
  Where: check (literal types in operator calls given to builtins). Source: REBUILD.md, "The format trials as recorded in the lab" (found, not fixed). Confidence: not rechecked.
- [ ] **`select` and `race` bodies aren't checked, nor `close` on every path, and `Task` isn't in written types.** `compiler/check` doesn't look inside `select`/`race`.
  Where: check (concurrency forms). Source: old IDEAS.md, "Concurrency". Confidence: not rechecked.

## Front end

- [ ] **Trait methods go into the module's global namespace.** A type's own methods no longer do; a trait's still do, by their short name (`mut table.insert(qualified(m, tm.decl.name), item)`), so `from m use describe` imports a trait's method as a function, and the trait's `pub` makes the method a public name of the module.
  Where: resolve.names_of (the `TraitDef` arm). Source: review front-end. Confidence: likely.
- [ ] **Refinements written as type arguments are hoisted to root-level aliases keyed by their printed text.** `text := type_text(a); if !contains(all, text) { … made.push((base, pred)) }`.
  Where: desugar.inline_refinements (compiler.desugar.st:1431), desugar.unrefined_type. Source: review front-end. Confidence: likely.
- [ ] **Markup is recognised by call shape, so user code is shown as markup.** `MethodCall { recv: Var("web"), name, args } => Some((name, args))`, and likewise `Call { callee: Var("web.…") }`. Any value named `web` with methods `element`/`children`/`attr` (a local, a parameter, a record) prints as `<…>`, which reparses as `std.web.element(…)`.
  Where: text.web_fn (compiler.text.st:504), text.expr_text → markup_view. Source: review front-end. Confidence: likely.
- [ ] **Script `edit` accepts a `comptime` that `check` refuses.** `strata --file F edit` of a script stores a `comptime` that `check` then refuses.
  Where: edit. Source: ledger F8. Confidence: likely.
- [ ] **Columns are in characters, except after a string, where they move by bytes; multi-line strings don't reset the column.** `lx.col += 2 + byte_len(s)`. The module doc says columns count characters. Inside a string `\n` bumps `lx.line` but never resets `lx.col`, and an escape counts as one character instead of two.
  Where: lex.string (compiler.lex.st:530). Source: review front-end. Confidence: sure.
- [ ] **The markup heuristic misreads keyword-led operands.** Only `return`, `in` and `assert` are excluded: `Ident(s) => !(s == "return" || s == "in" || s == "assert")`. So `else <p/>`, `await <x/>`, `spawn <p/>`, `=> … else <b>` all lex `<` as a comparison.
  Where: lex.ends_operand (compiler.lex.st:737). Source: review front-end. Confidence: likely.
- [ ] **Doc lines are trimmed, so indented doc examples lose their indentation.** Recorded in IDEAS.md:404 ("a `///` doc's indented example loses its indentation when `edit` reads it (doc lines are trimmed)").
  Where: lex.lex: `DocTok(trim(byte_slice(t, 3, …)))`. Source: review front-end; ledger T3. Confidence: sure.
- [ ] **Pattern parameters become `$pN` with `let`s at the top of the body, so `decreases` is refused.** `"a function with a parameter written as a pattern can't have a decreases clause yet"`. Recorded in IDEAS.md:1051. The `$p{len(out)}` rename is information passed by naming, and `text.fn_view` and `text.lambda_view` have to reverse it by matching `Let { value: Var(v) }` shapes.
  Where: parse.fn_rest (compiler.parse.st:3159), parse.params_bound. Source: review front-end. Confidence: sure.
- [ ] **Huge format widths silently become 0, and the overflow check is dead.** `width := … parse_int(w) ?? 0`, then `if w != "" && width > 18446744073709551615`. When `parse_int` fails the width is already 0, so the error is never given. The same applies to precision.
  Where: parse.parse_spec (compiler.parse.st:2130–2150). Source: review front-end. Confidence: likely.
- [ ] **The capability and impl "needs a body" checks are dead.** Both call `fn_rest(mut p, false)`, which sets `has_body := !optional_body || …`, so `has_body` is always true. Their `if !has_body` messages never fire: a missing body fails earlier with "expected `{`".
  Where: parse.capability_decl (3503), parse.impl_rest (3471). Source: review front-end. Confidence: sure.
- [ ] **Type parameters are not locals in expressions.** `T.empty()` is `MethodCall { recv: Var("T") }`. `module_path` returns None, then `expr(Var("T"))` runs `name(r, "T")`, which consults `r.visible` but not `r.tparams` (only `ty()` checks tparams).
  Where: resolve.expr, the `Var(x)` case (compiler.resolve.st:735). Source: review front-end. Confidence: possible.
- [ ] **Any global (non-local) name equal to a module path is read as that module.** `if contains(r.modules, path) { Some(path) }`. `r.modules` holds every module of the program and std, not only the imported ones. A root-level value or function sharing a module's name turns `x.f` into a call of `x.f`, which then fails with "module doesn't use". (No program reaching it was found: a global in an expression is a function or a capitalised type, neither written `x.f` with a module of its name.)
  Where: resolve.module_path (compiler.resolve.st:1366). Source: review front-end. Confidence: possible.
- [ ] **Use before import is accepted by `edit`.** In a package, a module naming a type of another module without importing it (`fn width(x: Widget)` with `Widget` in `m`, no `from m use Widget`) is accepted by `edit` and `check`; `run` then fails with "not compiled yet: the type `Widget`". `declarations.names_of` registers each type's, constructor's and trait's short name for the whole program (`names_in(d.module, t.name)`), so a short name defined in any module is known in all; it needs the short names per module (what the module defines and imports).
  Where: declarations.names_of, declarations.type_errors_in (`get(sc.types, name)`). Source: review front-end; review checker; ledger C6; reproduced 2026-11-28. Confidence: sure.
- [ ] **Mock types may be generated twice across incremental desugars.** `used` is collected from `decls` (the new batch) only. `mock_of` makes `$mock_T` and its impl every time a batch uses `mock T`. Nothing checks `context` for an existing `$mock_T`, unlike `anon_types`, which checks `have`.
  Where: desugar.with_models (compiler.desugar.st:107–149). Source: review front-end. Confidence: possible.
- [ ] **`comptime` outside functions, tests and impl methods is never folded.** Only `FnDef`, `TestDef` and non-derived `ImplDef` method bodies are checked. A `comptime e` in a field default, a type refinement, a trait's default method or a contract stays a `Comptime` node, which `eval` and the other passes treat as plain evaluation.
  Where: derive.holds_comptime (compiler.derive.st:2933). Source: review front-end. Confidence: possible.
- [ ] **`entry_strings` swallows errors.** `match strings(mut r) { _ => () }`. A corrupt table gives a partial list with no error.
  Where: binary.entry_strings (compiler.binary.st:2862–2868). Source: review front-end. Confidence: sure.
- [ ] **The 10000-level depth limit may still overflow the native stack.** Decoding recurses `expr → exprs → expr`, several frames per level. Whether 10000 levels fit on the stack isn't established; it is a guard, not a proof.
  Where: binary.max_depth (10000), binary.deeper. Source: review front-end. Confidence: possible.
- [ ] **`without_notes` keeps comments inside `assert … by` proofs, `calc` steps and derive clauses.** `AssertBy { cond, proof }` and `Calc(xs)` are not walked, so `Comment` statements inside a proof block stay. Editing a comment there, or on a derive clause, changes `code_hash`/`interface_hash`, which invalidates verify results and recompiles.
  Where: ast.bare_stmt (`_ => s`), ast.without_notes (`ImplDef(ImplDecl { ..i, … })` keeps `clauses` with their comments; `DeriveFnDef(x) => DeriveFnDef(x)`). Source: review front-end. Confidence: sure.
- [ ] **`calc_steps` leaves the first step's `_` as a variable.** `(Binary { op, left: Var("_"), right }, Some(p))` only matches after a step. A first step `_ <= c`, or a step after a non-binary step, keeps `Var("_")`, which later reads as an unknown variable instead of an error.
  Where: ast.calc_steps (compiler.ast.st:770-ish). Source: review front-end. Confidence: sure.
- [ ] **`tests_it` ignores shadowing of `it`.** `IsExpr { value: Var("it"), .. } => true`, even inside a lambda whose parameter is named `it`. `check.narrowed_result` would then narrow on the wrong fact.
  Where: walk.tests_it. Source: review front-end. Confidence: possible.
- [ ] **`let`/`for` patterns naming a removed variant still reject the edit.** Patterns outside `match` keep a removed variant and block the edit.
  Where: edit. Source: ledger F7. Confidence: likely.
- [ ] **The tree-sitter grammar doesn't know `decreases`.** Editors mis-highlight or mis-parse a `decreases` clause.
  Where: tree-sitter grammar. Source: ledger F10 (#461). Confidence: possible.
- [ ] **A private std name imported while std is read as headers is "unknown variable".** With std read as precompiled headers (`edit` without `--as-given`), `from std.json use hex_digit` gives "unknown variable `hex_digit`": the header lacks the name, and `use_errors_from` drops "module `std.…` has no …". `strata check` names it as private.
  Where: resolve.use_errors_from, std headers. Source: PR #651. Confidence: sure.
- [ ] **A bare record pattern `{ x, y }` is not a pattern anywhere.** `for` and `:=` now refuse a pattern that may not match (`check.unmatched_by`); a record pattern without its type's name is still not read as a pattern.
  Where: parse (patterns). Source: front-end-roundtrip PR. Confidence: sure.
- [ ] **A module has one import line per module.** Stored definitions are named by `desugar.decl_name`, and `use m`, `use m as x` and `from m use …` are all named `use m`, so `edit` refuses two of them for one module ("`m` is imported twice"). Naming `from m use …` apart changes every stored file's header names, which the 0.5.1 seed then reads as corrupt ("doesn't match its header entry"), so it waits for a release that reads both.
  Where: desugar.decl_name, binary (header entry names), main.given_twice. Source: front-end-roundtrip PR. Confidence: sure.


- [ ] **The refinement lint ignores shadowing.** For `ensures [1, 2].all(back -> back > 0)` with a named result `back`, it says the `ensures` "only constrains the result `back`" and suggests `back: List[Int] where [1, 2].all(back -> it > 0)`: the lambda's own `back` is taken for the result.
  Where: lint (results named in `ensures`, `renamed`). Source: desugar-hygiene-2 PR. Confidence: sure.
- [ ] **A type inlined into a union keeps its doc out.** `render`'s inlining of a member type leaves its `///` doc separate.
  Where: render (union members). Source: old IDEAS.md, "Doc comments on union members". Confidence: not rechecked.
- [ ] **Derives and `comptime`: an element at an index known only at compile time can't be read; "more than one `List` field" isn't reported; `setting(..)` reads no strata.toml.**
  Where: derive, comptime. Source: old IDEAS.md, "Derived traits, comptime". Confidence: not rechecked.
- [ ] **Desugared code names `take`, `len`, `to_list` and `real_of` plainly.** compiler/smt's loop rewriting (beside its `$for_xs{n}` names) and check's and codegen's internal `to_list`/`real_of` aren't hygienic, so a program's own function of that name may be taken.
  Where: smt (loop rewriting), check, codegen. Source: old IDEAS.md, "Desugared code calls the built-ins". Confidence: not rechecked.
- [ ] **A root-module local named like a rewritten function is rewritten too.**
  Where: desugar (rewritten calls). Source: old IDEAS.md, "Networking". Confidence: not rechecked.
- [ ] **A spread into a method is shown written out when another method of that name takes other parameters anywhere in the program or std.** std.array's `add(self, other)` beside a program's `add(mut self, x, y)`: `cli-spread_a_record_into_a_call` expects `mut t.add(p.x, p.y)`. Operator traits' impls don't count.
  Where: sugar (spreads shown again). Source: REBUILD.md, "The format trials as recorded in the lab" (found, not fixed). Confidence: not rechecked.

## Code generation

- [ ] **A method's type parameter known only from an untyped lambda argument is compiled as unknown, and the value it carries reads as 0.** std.actor's `Actor.ask[A](self, make: (Reply[A]) -> R) -> Option[A]` called as `counter.ask(reply -> Get(reply))` gives `Some(0)` where the server answered 3; `counter.ask((reply: Reply[Int]) -> Get(reply))` gives `Some(3)`. The checker infers `A = Int` either way. (Lab trial 11, case build-an_actor_serves_shared_state.)
- [ ] **A trait's default method leaks the elements of an unannotated `[]` on an early return.** In a default method generic over `R`, `mut out := []` filled by `mut out.push(R.parse(x)!)` frees the list but not its elements when `!` returns early: 2 objects live in the program below. The same body in a plain generic function frees everything, and `mut out: List[R] = []` in the default method frees everything (so the list's element type is lost in the default method's drop). `Database.select` in std.sqlite has the annotation for this reason.
  ```
  trait Parse { fn parse(s: List[String]) -> Result[Self, String] }
  type P = { name: String }
  impl Parse for P {
    fn parse(s: List[String]) -> Result[P, String] {
      if s[0] == "bad" { Err("no") } else { Ok(P { name: s[0] + "!" }) }
    }
  }
  trait Store {
    fn rows(self) -> Result[List[List[String]], String]
    fn all[R: Parse](self) -> Result[List[R], String] {
      rows := self.rows()!
      mut out := []
      for r in rows { mut out.push(R.parse(r)!) }
      Ok(out)
    }
  }
  type S = { n: Int }
  impl Store for S {
    fn rows(self) -> Result[List[List[String]], String] { Ok([["a" + "b"], ["bad"]]) }
  }
  fn get(s: S) -> Result[List[P], String] { s.all() }
  fn main() { print(get(S { n: 1 })) }
  ```
  `strata build` then `STRATA_MEMORY=check ./prog`: `15 allocated, 13 freed, 2 live`.
  Where: compiler.codegen (drops in default methods' instances) or the checker's type of `[]` there. Source: orm-through-capability PR #737. Confidence: confirmed.

- [ ] **A proven check at an expression written twice in a function stays.** A site is its expression's text (`text.check_site`), so `codegen.proven` leaves a check out only where its text occurs once in the function: `xs[i] + xs[i]` keeps both index checks though both are proven. An integer literal's check is decided while compiling (`codegen.literal_satisfies`), so two `mut i: Natural = 0` lose theirs; any other value keeps it. Node ids for sites would let it leave them out.
  Where: text.check_site, codegen.proven, smt (`Vc.here`). Source: verify-soundness-2 PR. Confidence: sure. Not done in the codegen-runtime-2 PR: smt and codegen would have to number the occurrences of a text the same way (both see only the expression, no position), so it is one change across smt and codegen.

- [ ] **No type checks and no verifier on the fast IR path.** `value(r, t)` returns a local of whatever type it has, never compared with `t`, so `store i64 %p` with `%p` a `ptr` builds an invalid instruction. LLParser would reject it (known bug #6 shows codegen does make such IR).
  Where: ir.c value (st:429), instruction, read_module; no `LLVMVerifyModule` anywhere in compiler/c. Source: review codegen. Confidence: sure.
- [ ] **A list literal of tuples or records is built again on every evaluation.** `constant_list` makes a constant block only of `Int` literals, string constants and field-less constructors, so `comptime decode(…)` in std.unicode (`perl_word`, `perl_space`, `perl_digit`, the grapheme tables) allocates hundreds of tuples on each call. std.unicode's property tests use flat `Int` tables (`flat`, `contains_bound`) for this reason.
  Where: codegen.constant_list. Source: speed-2 PR. Confidence: sure.
- [ ] **`matches` still parses and compiles its pattern on each call when the pattern isn't a literal or needs the Pike VM.** Only a literal pattern a DFA can match (`std.regex.matcher` gives `Deterministic`) is compiled while compiling; `\b`, line anchors and patterns past the DFA's limits go through `match_code` each time.
  Where: codegen.regex_matches, std.regex.match_code. Source: speed-2 PR. Confidence: sure.
- [ ] **The temporary file name does not include the PID.** Two processes writing the same entry write the same temporary file. One can rename it into place while the other has truncated and is rewriting it, so a reader sees a torn entry.
  Where: cache.write_entry (`tmp := path + ".tmp-" + sha256_hex(path + text)`), write_entry_bytes (`… + to_string(len(bytes))`). Source: review codegen. Confidence: likely.
- [ ] **Cancellation checks match methods by name.** `Fixed.take` checks for cancellation because `Line.take` waits.
  Where: codegen (cancellation). Source: ledger G13 (#435). Confidence: likely.
- [ ] **Remaining codegen gaps.** `[]` in a record literal, a list of a union of records inside a run-time `ensures`, the built-in `level_or_empty` on a Dict, the constructor `Cancel` in `strata_run_call`.
  Where: codegen. Source: ledger G21 (#455 partial). Confidence: possible.
- [ ] **Cold and warm builds of the same compiler differ by a few bytes.** `compile_part` reads parts with LLVM's IR parser, not c/ir.c's; one `eval` function's alignment differs.
  Where: codegen.compile_part. Source: ledger G26 (#434, #427). Confidence: likely.
- [ ] **Memory verdicts fall back to the worst case in five places.** Calls of a local closure keep every argument (`is_it(x)` in `codegen.hint_subject`). Operators other than comparisons keep their operands even when the result is only read, because an operator's `impl` isn't looked up. Built-ins that take a function (`map`, `filter`) count as storing their arguments. `stack_let` and `stack_arg` use roots' `kept` and run without types, so a kept field path also keeps a record off the stack. `builtin_head` counts the program's functions of that short name for a `String` receiver, so a std function named `split` makes `s.split(..)` keep `s`. An `Interp` with one part may give back its part, so `f"{p.name}"` stays kept.
  Where: codegen.kept_by, codegen.escapes, codegen.stack_let, unique.head_of, unique.builtin_head. Source: PR #654, PR #662, PR #669. Confidence: sure.
- [ ] **`mut_method` trusts `exit` of every short-name candidate for an unresolved receiver.** That is sound while every `impl` method is registered, and only while built-ins and mocks keep a `mut self` held once.
  Where: unique.mut_method. Source: PR #647. Confidence: possible.
- [ ] **A tuple or set holding a union value crashes at the end of `main`.** `type K = Int | String`, then `let u: (String, K) = ("p", 7); print(u.0)` prints `p`, then `crash (signal 11) in: stack: main`. The same for `Set[K] { 7 }`, `let u: List[(String, K)] = [("p", 7)]`, and `with(t, ("p", 7))` on a `Set[(String, KeyValue)]` (std.sqlite's `KeyValue`), in `run` and in a built executable (exit 139). `let x: K = 7` alone runs.
  Where: codegen (dropping a union value held in a tuple or a set). Source: old IDEAS.md, "Keys of tables" (the `with` crash in a cross-check); rechecked 2026-11-30 with v0.5.5 and a build of bb25ebe3. Confidence: confirmed.
- [ ] **Proven checks stay in trait methods' compiled code.** Compiled names differ from verify's labels.
  Where: codegen (removing proven checks). Source: old IDEAS.md, "Proven checks leave the compiled code". Confidence: not rechecked.
- [ ] **A nested comprehension whose inner source is an iterator needs a lazy `flat_map`.**
  Where: desugar/codegen (comprehensions over iterators). Source: old IDEAS.md, "Iterators and FiniteIterator". Confidence: not rechecked.
- [ ] **In-place updates don't reach paths deeper than one field, sums with several variants, or a `mut` field.**
  Where: codegen (in-place field updates). Source: old IDEAS.md, "Error handling, strings and mutation". Confidence: not rechecked.
- [ ] **A miscompile found with regions forced on is not fixed.** No reproduction was recorded with it.
  Where: codegen (scoped allocation from roots). Source: old IDEAS.md, "Memory: scoped allocation from roots". Confidence: possible.
- [ ] **The verifier crashed on body-walking functions (`smt.pass_walk`) at main b5ab99e1.** No function was recorded with it.
  Where: smt.pass_walk, unique. Source: old IDEAS.md, "Memory: static uniqueness". Confidence: possible.
- [ ] **`mut v.m(…)` reading `v` in another argument still finds it shared.**
  Where: unique (a mut receiver read by another argument). Source: old IDEAS.md, "A mut variable read by another argument". Confidence: not rechecked.
- [ ] **`unique`'s analyses each run in their own arena, a workaround for a flaky dup of a freed object.** The old note says it can go; it is still there (`arena(() -> analyzed(…))`).
  Where: unique (the per-analysis arena). Source: old IDEAS.md, "A flaky dup of a freed object". Confidence: possible (the cause may be fixed).
- [ ] **The empty list literal `[]` is allocated each time.**
  Where: codegen (list literals). Source: old IDEAS.md, "Memory: fixes by per-site counters". Confidence: not rechecked.
- [ ] **An assertion's message shows a record update lowered.** `p == Point { y: 3, x: p.x }` for `Point { ..p, y: 3 }`: `desugar.records_lowered` runs before codegen prints the expression (case `codegen-programs-4` blessed).
  Where: desugar.records_lowered, codegen (assertion messages). Source: REBUILD.md, "The format trials as recorded in the lab" (found, not fixed). Confidence: not rechecked.

## Runtime and core

- [ ] **`Taken` is a `FiniteIterator` over any iterator, but its `next` need not end.** The `take` doc says "Finite even when this iterator is not", and the `FiniteIterator` doc says "`verify` proves that a `for` loop over one ends".
  Where: core.iter `impl[I: Iterator[T], T] FiniteIterator[T] for Taken[I, T]` (core.iter.st:124); `Filtered.next`'s `loop`. Source: review core-runtime. Confidence: likely.
- [ ] **The JIT never frees modules.** `jit_fuzz_load` keeps up to 4096 (`static LLVMOrcLLJITRef fuzz_jits[4096]`), so a long-lived process grows with every `check`, then fails with "too many modules compiled".
  Where: compiler/c/jit.c. Source: ledger R2. Confidence: sure.
- [ ] **Every program linked with std polls for cancellation after each runtime call that may panic.** Recorded in IDEAS.md lab-fleet bugs: "Every program linked with std counts as supervising, so it polls for cancellation after every runtime call that may panic".
  Where: runtime.c soft_fault / strata_cancel_any (and codegen's cancel points). Source: review core-runtime; ledger G12. Confidence: sure.
- [ ] **A big integer literal is re-parsed on every evaluation.** `int_lit(s)` builds the number from its decimal digits each time it is called. IDEAS.md lab-fleet bugs: "An integer literal of 2^62 or more is re-parsed from its digits each time it is evaluated; `to_u64`'s precondition holds one, so every `n.to_u64()` allocates".
  Where: core.int.int_lit. Source: review core-runtime; ledger G11. Confidence: sure.
- [ ] **`len` on `Taken` and `Filtered` runs a copy, with the side effects of a real run.** `for _ in self { n += 1 }` on a copy. For a `Receiver`, the copy shares the channel, so `rx.take(3).len()` consumes up to 3 messages. A `Mapped` or `Filtered` closure runs twice.
  Where: core.iter Taken.len ("Counted by running a copy"), Filtered.len, FiniteIterator.get/at. Source: review core-runtime. Confidence: likely. Not fixed in the codegen-runtime-2 PR: it needs a decision. `len` of a `Taken` over an iterator that isn't finite can only be counted by running it, and making `Taken` finite only over a `FiniteIterator` (`len` = the smaller of `left` and the inner `len`) takes `to_list`, `fold` and `for`'s termination away from `gen.take(n)`. The `Taken` entry above (a `next` that need not end: `Filtered.next`'s `loop` over an iterator that isn't finite) is the same question.
- [ ] **The prover takes `matches` and `sum` of Floats to always return.** They have no `requires`, but `matches` fails on an invalid pattern and `sum(xs: List[Float])` on a total that isn't finite (core.builtins' header says so). `verify` of `print(matches("abc", "a(b"))` proves every check, then the cross-check faults ("a bug in the prover").
  Where: core.builtins `matches`, `sum`; smt (how a builtin without `requires` is encoded). Source: review core-runtime; codegen-runtime-2 PR. Confidence: sure.
- [ ] **`strata_host_run` leaks `argv` on early errors and is macOS-only.** `return NULL` after `cloexec_pipe` fails skips `free(argv[i])`. It uses `posix_spawn_file_actions_addinherit_np` and `addchdir_np` (Apple or very recent glibc), and `F_SETNOSIGPIPE` (macOS).
  Where: runtime.c strata_host_run. Source: review core-runtime. Confidence: sure.
- [ ] **Recursion depth depends on how a program runs.** A native binary's `main` runs on the default stack; the JIT uses a larger one.
  Where: runtime (stack). Source: ledger R6. Confidence: likely.
- [ ] **A line of input, a variable, an argument and the current folder can't report text that isn't UTF-8.** They read such bytes as U+FFFD (`str_lossy`), since `read_line`, `var`, `args` and `current_dir` give no `Result`. `read_line` also gives `None` on a read error, as at the end of the input.
  Where: runtime.c strata_host_read_line, strata_host_env_var, strata_host_args, strata_host_current_dir; std.io Console.read_line, std.process Environment. Source: PR runtime-concurrency-strings. Confidence: sure.

- [ ] **The task runtime builds only on arm64 macOS.** Tasks are coroutines on carriers (#709): the context switch (`strata_context_swap`) is arm64 assembly, I/O waits use kqueue, and `strata_blocking_call` relies on arm64's argument registers (8 integer, 8 float, in their own order). Another architecture stops at `#error`, and a system without kqueue doesn't build. Linux needs an epoll carrier and x86-64 its own switch and argument registers (6 integer, 8 float).
  Where: runtime.c (strata_context_swap, the carrier's kqueue, park_fd, blocking_call_job). Source: green-tasks PRs #709, #714. Confidence: sure.
- [ ] **A `blocking` `extern c` function takes at most 8 integer and 8 float arguments, and no struct by value.** Codegen copies the arguments into a 20-word block (`BlockingCall`), and refuses more with `not_yet`.
  Where: codegen.foreign_call / blocking_call; runtime.c BlockingCall. Source: green-tasks PR #714. Confidence: sure.
- [ ] **`all` and `any` have no `Dict` or `Set` overloads.** core/builtins declares them on `List` only.
  Where: core/builtins, smt.builtin. Source: old IDEAS.md, "Frames, key sets and uniqueness"; rechecked by reading core. Confidence: sure.
- [ ] **A string's `reversed` and `repeat` go through `join`.** Their costs are O(n log n) and O(t log n) (core/builtins' docs), where O(n) is possible. (`range(a, b)` outside a `for` builds the list, as its type `List[Int]` says.)
  Where: core/builtins `reversed(String)`, `repeat`. Source: old IDEAS.md, "Builtins viewable"; rechecked by reading core. Confidence: sure.
- [ ] **core.float's `float_show`, `float_fixed` and `float_parse` are unused.** No caller in core, the runtime or the compiler (runtime.c has its own `strata_show_float`, and codegen calls `strata_show_float_fixed`).
  Where: core/float. Source: old IDEAS.md, "Speed"; rechecked by grep. Confidence: sure.
- [ ] **Unused prelude dict and set functions.**
  Where: runtime/prelude.strata. Source: old IDEAS.md, "Known gaps" (lab-fleet tool bugs). Confidence: not rechecked.
- [ ] **A blocking wait looks at every thread.** O(threads) per blocking wait.
  Where: runtime.c (blocking waits). Source: old IDEAS.md, "Concurrency". Confidence: possible (the green tasks of #725 changed the scheduler since).
- [ ] **Counts by allocation site leave things out.** core.rt's and runtime.c's own operations, arena blocks and dups through trait tables aren't counted by site, and there are no counts of live objects by type.
  Where: runtime.c, core.rt (per-site counters). Source: old IDEAS.md, "Memory: per-site counters", "Memory: where memory goes". Confidence: not rechecked.

## std

- [ ] **`KeyValue == SqlValue` is false at run time for equal strings.** `it == v` between a `KeyValue` and an `SqlValue` that both hold the same `String` was false (the cross-check refuted `key_value_of`'s contract with `"13sc4yy"`); matching both to `String` first compares them right. Likely codegen's `==` across two unions sharing a variant type.
  Where: compiler.codegen (equality of different unions). Source: orm-through-capability PR #737. Confidence: likely (reproduction to cut down from `key_value_of`).

- [ ] **The fuzzer overflows its stack on a recursive union parameter.** Fuzzing a function taking std.orm's `Cond[R]`/std.sqlite's `Filter` (`Both`, `Either`, `Negated` holding filters) crashed with a stack overflow; generation needs a depth bound. Proven functions avoid it (`Todo.filter`).
  Where: verify's value generator. Source: orm-through-capability PR #737. Confidence: likely.

- [ ] **A refinement of a record read through `db.load` is unknown.** In `examples/todos_db`'s `finish`, `{ ..t, done: true }` of a `t` from `db.load(k)` keeps its refinement check at run time, since `R` is generic in `load`'s contract (see "The result of a generic record operation...").
  Where: compiler.smt. Source: orm-through-capability PR #737. Confidence: confirmed in todos_db.

- [ ] **A key of several columns can't be loaded or deleted through `Key[R]`.** `key_value_of` gives such a key as one `String` (`debug` of its values), and `Key.values` gives back one value, so `db.load(k)` of a `Key[Slot]` (`derive Table for Slot { key (shelf, slot) }`) is `Err(WrongParameters { given: 1, wanted: 2 })`. `build-std_orm` inserts its `Slot`s without loading them back. `KeyValue` needs a variant holding a list of values, or `Key[R]` the values themselves.
  Where: std.sqlite.key_value_of, std.orm.Key.values. Source: orm-through-capability PR #737. Confidence: confirmed.

- [ ] **No timeouts and no connection limit.** `serve` spawns `answer(conn, handler)` for every accepted connection with no bound. The reads (`next_line`, `exact`) wait forever. A client that opens connections and sends nothing (slowloris) holds a task, which is an OS thread (IDEAS, Concurrency step 1), per connection.
  Where: std.http.serve, serve_connection, read_request. Source: review std. Confidence: sure.
- [ ] **Bodies are UTF-8 text only, and have no streaming limit.** Recorded in IDEAS.md (std.http, "bodies are UTF-8 text. Not built: streaming bodies…, binary bodies"). So no images, uploads or gzip. `Body.rest()` reads with no `body_limit`.
  Where: std.http (Request.body, Response.body: String), Body.rest. Source: review std. Confidence: sure.
- [ ] **No byte-order mark.** A leading U+FEFF is read as a key and fails ("expected a key"). Editors on Windows write one.
  Where: std.toml.parse. Source: review std. Confidence: likely.
- [ ] **`Real` in a declared union is a new atom.** `type V = String | Real` makes `Real` an atom member of `V` (`V$own`), not core's `Real`: `Real.from_int(1)` as a `V` is "the built-in `from_int` on (V$own, Int)", and `derive Json for V` fails with "`make()` builds an atom". A union written inline (`{ v: String | Real }`) holds core's `Real`.
  Where: compiler resolve/check of union declarations. Source: std-correctness. Confidence: sure.
- [ ] **The prover gives up on `byte_slice` and `replace` of text that may not be ASCII.** `event_data(line)` (`byte_slice(line, 6, …)` after `starts_with(line, "data: ")`) can't be proven to satisfy `"data: " + it == line`, and `py_doc_line` can't keep `!contains(out, "\"\"")` through `out += "\\\""` (the solver gives up), so both carry weaker contracts than they meet.
  Where: compiler/smt string encoding (byte offsets, `str.contains` over concatenation). Source: std-correctness. Confidence: sure.
- [ ] **A query on a `Real` column is refused only when it runs.** `Item.price.lt(v)` and `order_by(Item.price)` give `NotRepresentable` from `all`/`first`/`count`/`delete`, not an error at check time: `match comptime T` isn't compiled in a generic function, and a bound can't say "not `Real`". A trait for SQL-ordered types would need user `distinct` types to implement it.
  Where: std.orm Compare for KeyPath, Query.order_by. Source: std-correctness. Confidence: sure.

- [ ] **A private std function hides a compiler function of the same name, under the 0.5.1 seed.** With a private `is_digit` in std.json, building compiler/ with the 0.5.1 release fails: "error in diff.name_prefix: `is_digit` is private to module `std.json`", though diff has its own `is_digit`. std's helpers were renamed around it (`json_digit`, `json_number_end`, `loose_char`, `ordered_cond`).
  Where: the seed's name lookup (lazy std, private names); check whether current compiler/ still does it. Source: std-correctness. Confidence: sure (seen with the seed).
- [ ] **std.regex.samples has no law: the one tried is unprovable.** The invariant fails when the predicate's receiver is a sum-typed value (element facts dropped), and `matcher`/`run_matcher` aren't shown to terminate. Work in progress on branch `regex-samples-law` (714f5aa). On main, `samples` has no `ensures`.
  Where: std.regex.samples, smt (element facts of sum-typed receivers), termination. Source: old IDEAS.md, "std.regex.samples matches its pattern"; rechecked by reading std.regex. Confidence: sure.
- [ ] **std.json's decoder crashes on an integer too large for a `Float`.** `verify` of examples/wasm reports `std.json.decode_as.for.Summary.10` refuted.
  Where: std.json (decode of numbers). Source: old IDEAS.md, "Derives on functions". Confidence: not rechecked.
- [ ] **Two tasks using copies of one connection aren't synchronized.**
  Where: std.net. Source: old IDEAS.md, "Networking". Confidence: not rechecked.
- [ ] **A web page's handler number can be stale if the page changes before its turn.** std.web's session runtime was deleted with Rust (ISSUES.md 19), so this holds once it is back.
  Where: std.web (handlers). Source: old IDEAS.md, "Web UIs". Confidence: possible.
- [ ] **`std.json.parse` makes one-character strings.** 65% of the peak memory on an 8 MB input.
  Where: std.json.parse. Source: old IDEAS.md, "Known gaps" (speed and memory). Confidence: not rechecked.

## Tools

- [ ] **An error in a std.orm function named `std.toml.key_value`.** A checker error in a function of std.orm was reported under std.toml's function of a similar name: the reported definition is looked up by short name across std's modules.
  Where: the checker's error labels. Source: orm-through-capability PR #737. Confidence: likely.

- [ ] **`strata move` refuses a function that uses `Array`'s impl.** Moving `schema_of` from std.orm to std.sqlite failed with "uses `std.array.impl std.array.Array`, which is private"; an `impl` isn't private and should move with no error. The code was copied by hand.
  Where: compiler (move's visibility check). Source: orm-through-capability PR #737. Confidence: confirmed once.

- [ ] **Editors don't know `blocking`.** The tree-sitter grammar and the Helix and VS Code highlighting don't know the `blocking` clause of an `extern c` function (#714); VS Code's grammar lists `noalloc` but not `blocking`.
  Where: editors/tree-sitter-strata, editors/helix, editors/vscode. Source: green-tasks PR #714. Confidence: sure.
- [ ] **`strata update` is a test-internal command: it takes a DIR, not names, and always exits 0.** `low_level` makes `update` always the internal step (`… | "update" | … => true`). `update_deps` reads `dir := get(args, 0) ?? "."` and `names := drop(args, 1)`. Errors only `print("error: " + e)`, and `code` stays 0.
  Where: main.command_line (`"update" => update_deps(…)`), main.low_level, main.update_deps. Source: review tools. Confidence: sure.
- [ ] **Renames may miss the names inside a `CondPat`.** `patterns_renamed` renames the patterns of `match` arms, `:=` bindings, `for` loops and for-patterns. A `CondPat`'s expression is renamed only if the expression pass reaches it; not checked.
  Where: refactor.patterns_renamed. Source: review tools; tools-4 PR. Confidence: possible.
- [ ] **`sync` checks every package in the repository, core included, with a reduced check.** It runs `discover` and then, for every package and script under the git top, `check_errors_of(program, std_imports(…), core, values)`. That includes `compiler/`, `core/` (checked like any package, though core "checks only as the runtime's compilation does"), `std/` and every example.
  Where: main.merged_checks. Source: review tools. Confidence: likely.
- [ ] **Selectors split on `,`, so impls with a comma in their name can't be named.** `impl Json for Dict[String, V]` can't be selected in `view` or `verify` (`views.select` splits on `,`).
  Where: views.select (compiler.views.st:46, 641); main.st:22846. Source: ledger T2 (#448). Confidence: sure.
- [ ] **Round-tripping `core/builtins` through a non-core file loses overloads.**
  Where: edit / view. Source: ledger T8. Confidence: likely.
- [ ] **`strata init` in `.` names the package `.`.** `name := match last_slash(dir) { … None => dir }`. Called with `process.current_dir()` this is fine, but a relative `dir` without a slash (`"."`, `"foo"`) gives `name = "."` or the bare argument.
  Where: codebase.init. Source: review tools. Confidence: possible.
- [ ] **Exit codes are inconsistent, and `fail_with`'s doc says 1 but it returns 2.** `/// … Returns exit code 1.` but the body ends in `2`. An edit rejected by the checker exits 1 (`Err(_) => 1`), a parse error in the same command exits 2 (`fail_with`), and a failed log append exits 1.
  Where: main.fail_with, main.edit_command, main.apply_edit. Source: review tools. Confidence: sure.
- [ ] **`piped_input` with `--rm` ignores slow piped input.** `if console.interactive() || driver_stdin_idle().to_int() == 1 { return if removing { Ok("") } … }`. `driver_stdin_idle` is "silent for 100 ms". `slow_producer | strata edit --rm X` then applies only the removal and drops the piped definitions without an error.
  Where: main.piped_input. Source: review tools. Confidence: possible.
- [ ] **`auto_commit = false` is found by substring, not by reading the TOML.** `index_of(manifest, "auto_commit = false") is Some`. `auto_commit=false` or extra spacing doesn't match. A comment containing the text does match, which turns commits off.
  Where: main.git_commit. Source: review tools. Confidence: sure.
- [ ] **`rename` accepts builtin names as the new name.** Keywords are refused (`parse.is_keyword`). `strata rename f len` is left to the checker: whether it catches the clash depends on resolve.
  Where: refactor.rename_one, refactor.is_name. Source: review tools. Confidence: possible.
- [ ] **`done --keep-holes` can produce duplicate hole names.** Holes are numbered from `len(p.holes) + 1` within a pending change and renamed `pending_k` → `todo_k` at `done`. A second pending change starts again at `pending_1`, so the next `done --keep-holes` makes a second `?todo_1` next to the first.
  Where: pending.keep_holes, main.apply_edit (`first`). Source: review tools. Confidence: likely.
- [ ] **merge-file's scratch folder is named by string lengths.** `tmp := (TMPDIR ?? "/tmp") + "/strata-merge-" + f"{byte_len(path)}-{byte_len(o)}"`. Two merges with paths of the same length (any two concurrent repositories or worktrees) share the folder, and `line_merge` writes `ours`/`base`/`theirs` there and then runs `remove_all(tmp)`.
  Where: main.merge_file_command (`tmp`), merge.line_merge. Source: review tools. Confidence: sure.
- [ ] **A rename or move `sync` can't follow is dropped without its error.** `merge.follow_rename` returns `None` when `rename_all` fails (`except { return None }`), and `follow_move` when `move_def` does (`Err(_) => None`), so `follow_renames` skips it as "nothing to follow"; the merge's check then fails on the old name, without the reason. (The similarity guess this entry named is gone: definitions are matched by id.)
  Where: merge.follow_rename, merge.follow_move, main.follow_renames. Source: review tools; tools-4 PR. Confidence: sure.
- [ ] **`setup-git` quotes the executable with single quotes.** `driver := f"'{exe}' merge-file %O %A %B %P"`. A path containing `'` breaks the driver. `setup-git` exits 0 when not in a git repository (`Err(_) => "."`), and it only prints a hint about `.gitattributes`.
  Where: main.setup_git_command, main.sync_command. Source: review tools. Confidence: sure.
- [ ] **`module_files` stops at depth 64 without a word.** `for _ in 0..64 { … }`. Deeper module files are left out of every package operation, including `upgrade` and `restore_files`, which deletes module files missing from `before`.
  Where: deps.module_files. Source: review tools. Confidence: sure.
- [ ] **The skill text is hard-coded strings that can drift from the CLI's usage.** `skill_text` holds its own copy of the commands and options, which can drift from `driver.usage_text`.
  Where: skill.skill_text. Source: review tools. Confidence: sure.
- [ ] **`edit` can't delete a detached `//` section banner.**
  Where: edit. Source: ledger T4. Confidence: likely.
- [ ] **`from m use f, g` with `--rm 'use m'` is refused.** `edit` reports "both given and removed".
  Where: edit. Source: ledger T5. Confidence: likely.
- [ ] **`strata diff` and `tour --check` report untouched `noalloc` functions as changed.** About 35 functions in untouched core modules show "signature changed".
  Where: diff. Source: ledger T9. Confidence: likely.
- [ ] **The merge driver re-encodes a definition with different bytes.** `smt.infer_invariants` came out with the same code and different bytes.
  Where: merge-file. Source: ledger T11. Confidence: likely.
- [ ] **An edit turns a compatibly broken use in an erroring definition into a hole.**
  Where: edit (pending changes). Source: ledger T15. Confidence: likely.
- [ ] **A run killed by SIGKILL leaves its `smt/PID` folder.**
  Where: verify scratch. Source: ledger T23. Confidence: likely.
- [ ] **Calls in contracts are not marked before a rename.** `mark_method_calls` doesn't infer calls in `requires`, `ensures`, invariants and models, so a method rename there follows the "no other method of that name" rule. `merge.follow_rename` and `diff` call `rename_all` without marking calls at all. A missed call makes the post-rename check fail, so nothing is changed silently.
  Where: check.mark_method_calls, rename.rename_all, merge.follow_rename, diff. Source: PR #626. Confidence: sure.
- [ ] **A new definition that calls existing ones is shown above them, with the module's top comment.** The stored order is kept (the new one goes last); `view`'s reading order puts a caller above its callees, and the module's top comment, stored as the first definition's comments, moves with that definition. `strata new` does the same.
  Where: views.order, views.reading_order. Source: PR #641; tools-4 PR. Confidence: sure.
- [ ] **Inserting an `else if` shows edits to every later branch.** The tree nests the chain, so diff pairs branches by position. Lining chains up as lists would fix it.
  Where: tree.changes, diff. Source: PR #630. Confidence: sure.
- [ ] **The claim lint is tested by examples only.** `compiler/claims` has `test` blocks and no contract. In a sample of 25 flags, 3 were false positives; rule lists and term definitions are the usual kind.
  Where: claims. Source: PR #622. Confidence: sure.
- [ ] **A whole-std `verify --require proven` takes more than 300 s: some std.array cross-checks run for minutes.** `verify 'std.array.*' --require proven --no-cache` prints 118 verdicts and is stopped at 300 s; the solver's share is 10 s. Alone, `std.array.ArrayI32.reshape`, `.row`, `.sum_axis` and `.dot` each go past 120 s, `.add`, `.sub` and `.mul` take about 30 s; `reshape` with `--cross-check 0` is proven in 6 s. A fuzz case's step budget (`cross_checked`: 200,000) counts loop passes and calls (runtime.c `strata_step`), not the work of a builtin: a sample of the stuck run sits in `strata_concat`'s `memmove`, so a few steps on large generated arrays (a stride-0 view's `count(shape)` can be far beyond its data; `gather` does `out.grow(n)`) take minutes.
  Where: main.cross_checked, main.fuzz_run, runtime.c `strata_step` (what a step counts), std.array.gather. Source: verify-speed PR. Confidence: sure (the time and where it goes); likely (which builtin).
- [ ] **`docs/std` is behind std.** Regenerating it rewrites 25 pages.
  Where: docs/std. Source: PR #623. Confidence: possible.
- [ ] **The invariants an edit's search writes are committed apart from the edit.** `write_found` writes them (with their log entry, in one step) after the edit is logged and committed, then commits again. A refused second commit now fails the command (exit 1; `verify --find-invariants` exits 4).
  Where: main.write_found, main.search_invariants, main.apply_edit. Source: tools-dataloss-3 PR; tools-4 PR. Confidence: sure.

- [ ] **`strata init --help` makes a package.** It writes `strata.toml` and `strata.log` in the current folder instead of showing help.
  Where: main.init_command (`--help` not read). Source: tools-4 PR. Confidence: sure.
- [ ] **`--file core edit builtins` with one new builtin reports 37 definitions changed.** `cd core && strata edit builtins` with the same text was not compared; the other 36 may be re-encoded with no change of code.
  Where: main.edit_file (core's folder). Source: tools-4 PR. Confidence: possible.

- [ ] **A crash in the runtime while it holds `chan_lock` hangs a trapped run.** Under a trap (a test, a fuzz or replay run), a signal in runtime code that holds `chan_lock` (as `strata_task_drop` did for a record named `Task`) goes to `strata_contain_fault`, whose `record_panic` locks `chan_lock` again: the thread waits on itself, and `verify` sits idle (0% CPU) with no verdict. Seen as the hang of `smt-a_type_named_task_is_the_programs_own` (`sample`: `strata_task_drop` → `_sigtramp` → `fault_raise` → `strata_contain_fault` → `record_panic` → `__psynch_mutexwait`). The cause of that crash is fixed; any other crash under `chan_lock` still hangs instead of giving a fault.
  Where: runtime/runtime.c strata_contain_fault, record_panic; the fuzz run has no time limit of its own. Source: main-cases-green-4 PR. Confidence: sure (sampled).
- [ ] **Stale header dependency lists change a module's bytes at the next edit.** `std/json.strata`'s entry for `default_keys` listed the `uses` of a build before `impl Eq for SortedDict`/`SortedSet` (#702; json was last written by #703, branched before it), so an edit giving the definition back as it was rewrote the entry and the file differed (`cli-std_edit_keeps_stds_names_and_stays_out_of_git`). That entry is stored again here; other entries of std's and compiler's files may be stale the same way, and nothing reports it (`strata upgrade` rewrites them all).
  Where: binary header `uses` of definitions untouched by an edit; no check of freshness. Source: main-cases-green-4 PR. Confidence: sure for json, unknown for the rest.
- [ ] **`verify` ignores a second selector without a word.** `strata --file compiler verify 'markdown.inline' 'main.doc_command'` verifies `markdown.inline` only and exits 0; the usage is `verify [SELECTOR]`.
  Where: main (verify's arguments). Source: found while reconciling the old IDEAS.md lines, 2026-11-30, v0.5.5. Confidence: confirmed.
- [ ] **`refs` doesn't find a program's uses of a builtin.** With `print(xs.reversed())` in `main`, `strata --file h.strata refs reversed` says "`reversed` names nothing here (try `strata find reversed`)".
  Where: main refs. Source: old IDEAS.md, "Builtins viewable"; rechecked 2026-11-30 with v0.5.5. Confidence: confirmed.
- [ ] **`--json` is missing on `view`, `render`, `interface`, `status`, `done`, `test` and `run`.** `view regex --json`: "unknown option `--json`"; `test --json` prints text.
  Where: main (those commands). Source: old IDEAS.md, "Known gaps"; rechecked 2026-11-30 with v0.5.5 for `view` and `test`. Confidence: confirmed for those two.
- [ ] **The header hashes the stored bytes, while the log and verdicts hash the written form.** A module shown alone can't tell apart names from two `*` imports.
  Where: binary (header hashes), store, views. Source: old IDEAS.md, "Storage: the tree, in binary". Confidence: not rechecked.
- [ ] **`strata --file std edit` stores std modules under local names.** `strata --file std edit std.regex` auto-commits and rewrites all std files with the module name lost.
  Where: main edit (`--file` of a package folder). Source: old IDEAS.md, "Speed". Confidence: not rechecked.
- [ ] **The open-holes count after an edit covers only the changed definitions.**
  Where: main edit. Source: old IDEAS.md, "Speed". Confidence: not rechecked.
- [ ] **`desugar(lib)` runs twice per check.**
  Where: main (check). Source: old IDEAS.md, "Speed". Confidence: not rechecked.
- [ ] **Generated docs keep pages of modules that are gone.**
  Where: docgen. Source: old IDEAS.md, "Generated docs" (std.regex has its module doc now). Confidence: not rechecked.
- [ ] **PR tours: a fold inside an open left-out change toggles only when first on screen; a diff fold holds one level; doc diffs show as one line.**
  Where: tour. Source: old IDEAS.md, "PR tours". Confidence: not rechecked.
- [ ] **Docs in the terminal: a colored span wrapped keeps its color on the indentation; code in a heading isn't colored; core modules list no builtins.** (Trimmed `///` lines are the Front end entry.)
  Where: markdown, main doc. Source: old IDEAS.md, "Docs in the terminal". Confidence: not rechecked.
- [ ] **`views.depth_first`'s worklist isn't shown to terminate.**
  Where: views.depth_first. Source: old IDEAS.md, "view in reading order". Confidence: not rechecked.
- [ ] **About 2 s of a `strata diff` is spent outside the diff, and log-mode verdict lookups encode every definition.** Reading std, hashing the tree, git.
  Where: diff, main. Source: old IDEAS.md, "strata diff in seconds". Confidence: not rechecked.
- [ ] **`strata resolve core/rt.strata` stores core calls qualified, so core.rt's build drops every function.**
  Where: main resolve, merge. Source: old IDEAS.md, "Diff and three-way merge on trees". Confidence: not rechecked.
- [ ] **The level-0 map says `fn` for a lemma, and `view` of a module hides lemmas with no marker.**
  Where: views (the map, hidden lemmas). Source: old IDEAS.md, "Written proofs". Confidence: not rechecked.
- [ ] **Editors: no highlight capture for a record pattern's rest, and VS Code's grammar knows no records or spreads.** highlights.scm names no `rest_pattern` (locals.scm does); strata.tmLanguage.json has no spread.
  Where: editors/tree-sitter-strata/queries/highlights.scm, editors/vscode/syntaxes/strata.tmLanguage.json. Source: old IDEAS.md, "Structural records"; rechecked by grep. Confidence: likely.
- [ ] **A refused rename follow leaves references to the old name for `sync`'s check.**
  Where: sync, refactor. Source: old IDEAS.md, "Git, diffs and review". Confidence: not rechecked.
- [ ] **`view --graph` passes 4.5 GB, and `check` of compiler keeps 112 MB read by `read_bytes`.**
  Where: views (graph), main check. Source: old IDEAS.md, "Known gaps" (speed and memory). Confidence: not rechecked.
- [ ] **Tests compiled bare aren't run.**
  Where: main test. Source: old IDEAS.md, "Tool fixes". Confidence: not rechecked.
- [ ] **In the REPL, `process.args()` under `--allow process` is the REPL's command line.**
  Where: main repl. Source: old IDEAS.md, "strata repl". Confidence: not rechecked.

## Test cases failing on main

- [ ] **Nothing checks that a WebAssembly module starts again after a fault.** `build-wasm_ts` checked it with `clamp`'s broken `requires`, which is an `arguments` answer since #721 (`Self.try_call` checks the `requires`); examples/wasm has no other function that can fault, so the loader's restart after `strata_wasm_fault` is untested.
  Where: tests/cases/build-wasm_ts, examples/wasm, the TypeScript loader (derive TypeScript). Source: main-cases-green-5 PR. Confidence: sure.

- [ ] **`verify --termination` spends 70-90 s in `markdown.render`'s invariant search, which finds nothing.** The whole of compiler/ takes about 120 s, `main.*` and `tour.*` about the same, as they reach it. `markdown.render`'s `while i < n` has no bound shown, so `analyze_with` encodes the function again with the search (`Methods.search` 2, `--termination` only): its loops' Houdini questions come one after another, and about 35 of them run to the 20M-unit search limit and answer `unknown` (3-6 s each, string facts: `utf8_len`, `str.in_re` ASCII tests, `str.substr`). The verdict stays unknown. Nothing of `--termination` is cached between runs, so `main.*`, `markdown.*` and `tour.*` each search it again.
  Where: termination.analyze_with (`verify: termination: searched`), smt.drop_falsifiable, smt.infer_invariants, main.termination_file (no cache). Source: verify-speed PR. Confidence: sure (`STRATA_SOLVER_LOG`).
