# Audit: compiler-next/elaborate/

Read-only audit. Nothing was run. Paths are relative to `next/compiler-next/elaborate/`. The audit covered patterns, purity, and parts of declare, infer, types, module and settle. It did not read all 20k lines.

## 1. HIGH, CONFIRMED: a capability can be stored in a sum member, a generic record, a list, or a mixed structural record

- **Where:**
  - `declare.strata:1252` (`field_node` uses the shallow `is_capability`)
  - `declare.strata:1340-1375` (`sum_value` never checks a wrapper or tuple payload)
  - `infer.strata:3830` (`is_capability`)
  - `infer.strata:10025-10061` (`refuse_made_capability`)
- **Defect:** SPEC 6.9 says a capability is held only in parameters and locals, and that a named record can't hold one. Four checks fall short:
  - `field_node` refuses a field only when the field's own type is a capability. It does not look through `List`, `Dict`, tuples, generic arguments or nested records.
  - `sum_value` puts a wrapper payload (`Held(T)`) or a tuple payload through `type_node` with no capability check.
  - `refuse_made_capability` checks only `ListLiteral`, `Tuple` literals and `Construct` of a type that is itself a capability.
  - `is_capability` on a structural record needs *all* of its fields to be capabilities. So `{ files: Files, n: s64 }` is not treated as one.
- **Failing programs (all accepted):**
  ```
  type Stash = Held(Files) | Empty          // wrapper payload: unchecked
  fn keep(cap files: Files) -> Stash { Held(files) }   // Construct of Stash: Stash is no capability

  type Box[T] = { v: T }
  fn boxed(cap files: Files) -> Box[Files] { Box { v: files } }

  type Bag = { all: []Files }               // is_capability(List[Files]) is false

  fn single[T](x: T) -> []T { [x] }         // List[T], T unbounded: not refused
  fn listed(cap files: Files) -> []Files { single(files) }
  ```
  Each one lets a capability be returned, stored, or captured by a lambda, which defeats SPEC 6.9's "a function type with no `cap` parameter reaches none".
- **Fix:** Add `holds_capability(type)`, which looks through arguments, fields, elements and member payloads (`type_holds` already has the walk). Use it in `field_node` and in member payloads. For generics, check at instantiation: refuse a type argument holding a capability for any parameter not bounded by a capability contract, in `Construct`, calls and type applications.

## 2. HIGH, CONFIRMED: a lambda can capture a capability through a local alias

- **Where:** `infer.strata:7392-7400` (`binding_pattern` binds with `capability: false`) and `infer.strata:2523`. Only `infer.strata:5874` (parameters) sets `capability: true`.
- **Defect:** The no-capture check and the task-lending check (`capability_used`) only fire for bindings marked `capability`. Only `cap` parameters are marked, so a local alias escapes both.
- **Failing program (accepted):**
  ```
  fn leak(cap files: Files) -> () -> String {
    f := files
    () -> f.read("x") or ""
  }
  ```
  The same alias also escapes the "lent to one task" rule: `g := counter; spawn { g.bump() }; counter.bump()`.
- **Fix:** In `binding_pattern` and in parameters bound by other patterns, set `capability: is_capability(state, declared)` instead of `false`.

## 3. MEDIUM, CONFIRMED: R1b refuses distinct sums whose members share only a head key

- **Where:** `module.strata:1765-1795`
- **Defect:** The set of a sum's members is built from the `TypeNamed` keys alone:
  - type arguments are dropped;
  - tuples, structural records and function types are skipped.
- **Failing programs (wrongly refused, "has the same members"):**
  ```
  type A = X | List[s64]
  type B = A | List[String]     // flattened keys {X, List} == A's
  ```
  ```
  type P = Y | (s64, s64)
  type Q = P | (String,)        // tuples skipped: keys {Y} == P's
  ```
- **Fix:** Compare the flattened member *types* (key plus arguments, structural types included) as sets.

## 4. MEDIUM, CONFIRMED: a bare type parameter bounded by `Error` is refused in a sum

- **Where:** `declare.strata:1466-1474`, `infer.strata:1586-1593`
- **Defect:** SPEC 6.1 says "a parameter bounded by `Error` may stand bare ... `T ! E | TimedOut`". Both checks refuse every `TypeGeneric` without looking at its bounds.
- **Failing program (wrongly refused):**
  ```
  fn f[E: Error](x: s64 ! E | TimedOut) -> ...
  ```
- **Fix:** Skip the report when the parameter's bounds include core's `Error`, or a contract under it.

## 5. MEDIUM, PLAUSIBLE: purity treats every call through a bound or contract as reaching every impl of that method name

- **Where:** `purity.strata:233-246` (`known_reaches`)
- **Defect:** A call through a bound `I: Iterator[T]` reaches every impl's `next`, including `impl Iterator for Receiver[T]`. That impl calls `recv`, then `runtime_channel_receive`, an extern that is not pure. So every generic function that iterates through `Iterator` comes out impure and unsealed. `verify` never fuzzes it, and `view` never shows it pure.
- **Not checked:** how `for` lowers in next/.
- **Fix:** For a `Bound` target, keep the call open until monomorphisation. Or judge the generic function's purity by its bound's contract laws rather than by the union of every impl.

## 6. LOW, PLAUSIBLE: a function value passed as an argument does not make its receiver impure

- **Where:** `purity.strata:186-219` (`scan`): a call through a local function value (`_ => ()`) records nothing.
- **Defect:** `fn apply(f: (x: s64) -> s64) -> s64 { f(1) }` is pure. A caller that names an impure `g` (one calling a non-`pure` extern, which needs no capability) is impure, but `apply` stays sealed.
- **Failing scenario:** If the fuzzer makes function-typed arguments from named functions, `fuzz_only_pure` is broken for `apply`.
- **Fix:** Document the exemption as a contract on sealed functions. Or treat a call through a function-typed parameter as reaching every non-pure extern reachable from a function type with no `cap` parameter.

## 7. LOW, CONFIRMED: reachability misses unreachable `[x, ..]` arms

- **Where:** `patterns.strata:126-135` (a `ShapeNode` vector goes straight to `missed_under`) and `patterns.strata:286-297`
- **Defect:** When the vector is a list pattern with `more: true`, it is treated as a single constructor. It is never split into its exact lengths, so earlier rows covering it piecewise are dropped by `parts_under`.
- **Failing program (no "no value reaches this arm" error):**
  ```
  match xs { [] => 0, [_] => 1, [_, _, ..] => 2, [_, ..] => 3 }
  ```
  The last arm is unreachable but is not reported. SPEC 6.5 makes that an error.
- **Fix:** In `missed`, when the vector head is a `ShapeNode` list with `more`, split it into the signature's list constructors (as the `ShapeAny` branch does) before specialising.

## 8. LOW, CONFIRMED: two constant names with equal values are different constructors

- **Where:** `infer.strata:7231-7240`
- **Defect:** A constant pattern's shape is a `LiteralConstructor` keyed by the constant's *name*. So `match n { 1 => a, ONE => b }`, with `ONE = 1`, gets no unreachable-arm error.
- **Fix:** Key the shape by the constant's folded value when it is a literal.

## 9. LOW, CONFIRMED: a match on an empty type with no arms reports an uncovered `_`

- **Where:** `patterns.strata:85-91`
- **Defect:** With `rows.len() == 0`, `missed` returns `["_"]` even when the subject's signature is empty (a sum with no members). The `is_never` guard at `infer.strata:8253` covers only core's `Never`, not `Never` reached through an alias.
- **Fix:** Before reporting, ask `signature` whether it is `Some([])`.

## 10. LOW, CONFIRMED: repository-rule breaches (CLAUDE.md)

- **`infer.strata:6292`:** `declared := if mutable && pattern.annotation is None { typed.type_ } else { typed.type_ }`. Both branches are the same; remove the `if`.
- **`patterns.strata:66-68`:** "Each row and `vector` have one shape for each type" is a precondition written as prose. It should be a `requires` on `missed`.
- **`types.strata:142-146`:** the doc on `fits` says "Type arguments must be equal (variance is not built)", but `fits_arguments` does implement variance. The comment states a fact about the code, and the fact is stale.
- **`types.strata:398-400`:** "false, with nothing to rely on in `solver`" is a contract left as prose. Callers in `fits_arguments` (the invariant case) and `same_arguments` mutate the solver they are given and depend on an outer trial copy. Put it in an `ensures`, or make `unify` restore the solver on failure.
- **`purity.strata:31-36`, `pure_functions`:** the doc says "no channel operation", but `scan` detects only spawn, await, select and race. `send`/`recv` count only because their core bodies call non-pure externs. State that as a law, not prose.
- **`declare.strata:1289-1440` (`sum_value`) and `infer.strata:3780-3790` (`coerce`):** names such as `declared_value_2` … `declared_value_5` and `message_2` / `message_3` are numbered names, not meaningful ones.
