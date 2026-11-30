# Gaps the port found

What `next check next/compiler-next` still refuses (42 problems, in `lex`, `walk`, `layout`, `infer`, `types`, `parse_expressions`, `sha256`, `lab_backend`), with a minimal example each. Each is elaborate's or core's to settle; `next/tools/port.py` works around none of them.

## Elaborate

1. **A literal of a refined record type** is refused for its field order, though the fields are in the declared order (`lex`: `Scan`, 6 problems).

   ```strata
   pub type Scan = { pub tokens: List[Int], pub starts: List[Int], pub end: Int }
     where len(it.tokens) == len(it.starts)

   fn scan(_position: Int) -> Scan {
     tokens: List[Int] = []
     starts: List[Int] = []
     Scan { tokens, starts, end: _position + 1 }
   }
   // fields are written in the order the type declares them: `starts` comes earlier
   ```

2. **A list literal of one member, added to a list of its sum** (`walk`: 6, `layout`: 2, `infer`: 1).

   ```strata
   type Document = | Line(String) | Words(String)

   fn both(_items: List[Document]) -> List[Document] {
     [Line("")] + _items
   }
   // no impl of `Add` takes `List[Line]` and `List[Document]`
   ```

3. **A constructor left out in an element assignment** (`types`: `mut solver.bindings[index] = bound`, a `List[Option[Type]]`).

   ```strata
   fn bind(mut _xs: List[Option[Int]], _index: Int, _bound: Int) {
     mut _xs[_index] = _bound
   }
   // no impl of `Index` takes `List[Option[Int]]` and `Int` and `Int`
   ```

4. **`x!` on a value narrowed to `Ok`** (`parse_expressions`: `parse_bracket`).

   ```strata
   fn narrowed(_text: String) -> Result[Int, String] {
     values := read(_text)
     if values is Ok(_) {
       return Ok(len(values!))
     }
     Ok(0)
   }
   // `Err` is not a member of `Ok[List[Int], String]`
   // no value reaches this arm: the arms before it match everything it does
   ```

5. **A hole as a law's proof** (`law … holds … by ?proof`): "write the type here: it could not be inferred". The script leaves the proof holes of `lex`, `bytes` and `decode` out (11 laws).

6. **A free call whose receiver is a literal**: `max(0, n)` finds several `max` ("`_` has several methods `max`"); `max(n, 0)` is taken. One place in `lab_backend`, turned round by the script's fix-up table.

## Core

7. **`all` over a range**: `all(0..len(xs), i -> xs[i] >= 0)` (`lex`: four invariants and refinements). `Range[Int]` has no `all`.
8. **`repeat`**: `repeat("0", count)` (`lab_backend`: two calls). `String` has no `repeat`.
9. **Bit operations on `Int`**: `&`, `^`, `<<`, `>>` (`sha256`: 14 problems; its words are `Int where it >= 0 && it < 4294967296`). `Int` has no `BitAnd`, `BitXor`, `Shl`, `Shr`.
10. **The outside world** (`core.interim`): a program has no exit code, no error output, no environment variable, no working folder for `run_program`, and can't remove a file or make a folder. `main.st` prints its problems on standard output and has no `run` command.

## What the lab code needed, and the script does

- Modules that import each other (`parse_expressions`, `parse_types`, `parse_patterns`, `parse_statements`) are one module, `parse_expressions` (SPEC.md 5.7).
- An argument that overlaps a `mut` argument of its call is bound first (SPEC.md 6.11), in a local named for the parameter it fills (92 calls).
- `x or d + y` is written `(x or d) + y` (SPEC.md 2.9); a proof's `if` gets an empty `else` (8.4); a law's `decreases` is dropped (2.3 gives a law none).
- A member named bare in a pattern gets its payload (`is Some` is `is Some(_)`); sum members of other modules are imported by name; a module named as `module.name` is imported whole.
- A call's spread is written out (`f(...r)` is `f(r.a, r.b)`): with `_` parameters there is no name to fill by.
- `xs[..n]` is `xs[0..n]` and `xs[a..]` is `xs[a..len(xs)]`: `List` has `Index` for `Range[Int]` only.
- `byte_at` is wrapped in `Int(…)`; `chr(c)` is `String.from_code_point(c) or ""`; `to_string(x)` is `Display.text(x)`; `byte_slice` is `slice`; `Dict[K, V] {}` is `Dict {}`.
- `AtComptime` keeps its name: `tree` already has the member `Comptime { value }`, and elaborate takes `Comptime` as that one.
- Two binders that shadowed are renamed in the lab modules (`arms` in `sugar_readers.read_handled`, `read` in `print_expressions.nested_place_form`), and `parse_types.parse_member` is `parse_type_member`.
- `files` and `main` are written by hand over `core.interim`; the test modules (`*_tests`, `print_round_trip`, `binary_corpus`, `binary_laws`, `samples`, `lab_backend_samples`) and the tests that take a capability are left out.

## The build, tried on a copy with each gap worked round by hand

With the ten gaps patched in a scratch copy (and `sha256`, `hashes`, `evidence`, `encode`, `decode` left out), `next check` passes and `next emit` writes the compiler's lab text in 55 s: 33,985 lines, 1.1 MB. `next build` then did not finish: the lab's `strata edit --as-given` of that one text was still running when the guard's 600 s ended (67 s of user time, 16 % of a CPU). The fixed point needs the lab text taken in faster: several modules' texts, or the stored form written directly.
