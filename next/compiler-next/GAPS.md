# Gaps the port found

`next check next/compiler-next` passes. `next build next/compiler-next -o EXE` stops in the lab backend on two things, both in `lex`:

1. **A literal of a refined record type** (`Scan { tokens, starts, ends, end }`, where `type Scan = { … } where …`): "lab backend: a constructor of a type that is not a record, a tuple, a wrapper or `distinct` is not mapped to lab code".

   ```strata
   pub type Scan = { pub tokens: List[Int], pub starts: List[Int] }
     where len(it.tokens) == len(it.starts)

   fn scan() -> Scan {
     Scan { tokens: [], starts: [] }
   }
   ```

2. **`all` over a range** in a loop's invariant (`invariant all(0..len(starts), i -> starts[i] <= ends[i])`): the lab text calls the lab's `all` with core's `Range[Int]`, which the lab refuses ("no version of `all` accepts (Core_collections__Range[Int], (Int) -> Bool)").

## The fixed point, on a copy without those two

With `Scan`'s refinement and the two `all` invariants of `lex.scan` taken out of a scratch copy (nothing else changed):

- `next0 build` (the lab-built driver) builds `next1` from the copy.
- `next1 check` passes and `next1 emit` gives the same lab text as `next0 emit` on each program of `next/examples/run` (10 of 10).
- `next1 emit` of the copy gives the same bytes as `next0 emit` of it (1,468,483 bytes): the fixed point. `next0` takes 77 s for it, `next1` 2 s.

## Settled since the first list

The elaborate and core gaps (a refined record's literal, a list literal of one member joined to a list of its sum, a constructor left out in an element assignment, `x!` on a narrowed value, a hole as a law's proof, a free call with a literal receiver, `all` over a range, `repeat`, bit operations on `Int`) and the outside world of `core.interim`.

## What the lab code needed, and the script does

- Modules that import each other (`parse_expressions`, `parse_types`, `parse_patterns`, `parse_statements`) are one module, `parse_expressions` (SPEC.md 5.7).
- An argument that overlaps a `mut` argument of its call is bound first (SPEC.md 6.11), in a local named for the parameter it fills.
- `x or d + y` is written `(x or d) + y` (SPEC.md 2.9); a proof's `if` gets an empty `else` (8.4); a law's `decreases` is dropped (2.3 gives a law none).
- A member named bare in a pattern gets its payload (`is Some` is `is Some(_)`); sum members of other modules are imported by name; a module named as `module.name` is imported whole; imported names used nowhere are dropped.
- A call's spread is written out (`f(...r)` is `f(r.a, r.b)`): with `_` parameters there is no name to fill by.
- `xs[..n]` is `xs[0..n]` and `xs[a..]` is `xs[a..len(xs)]`: `List` has `Index` for `Range[Int]` only.
- `byte_at` is wrapped in `Int(…)`; `chr(c)` is `String.from_code_point(c) or ""`; `to_string(x)` is `Display.text(x)`; `byte_slice` is `slice`; `Dict[K, V] {}` is `Dict {}`.
- `AtComptime` keeps its name: `tree` already has the member `Comptime { value }`, and elaborate takes `Comptime` as that one.
- Four binders that shadowed are renamed in the lab modules (`arms` in `sugar_readers.read_handled`, `read` in `print_expressions.nested_place_form`, `place` in `infer.impls_taking`, `binder` in `infer.matching`), and `parse_types.parse_member` is `parse_type_member`.
- `files` and `main` are written by hand over `core.interim` (`main` has no `test` and no `dump` command yet); the test modules (`*_tests`, `print_round_trip`, `binary_corpus`, `binary_laws`, `samples`, `lab_backend_samples`) and the tests that take a capability are left out.
- A build's output goes outside the package folder: `EXE.lab.st` inside it would be read as a module.
