# Gaps the port found

What `next check next/compiler-next` still refuses, with a minimal example each. Each is elaborate's or core's to settle; `next/tools/port.py` works around none of them.

## Elaborate

1. **A literal of a refined record type** is refused for its field order, though the fields are in the declared order (`lex`: `Scan`).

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

2. **Assigning through a nested place** is not built (`types`: `mut solver.integer[other] = true`, three places).

   ```strata
   type Solver = { flags: List[Bool] }

   fn set_flag(mut _solver: Solver, _index: Int) {
     mut _solver.flags[_index] = true
   }
   // assigning through a nested place (`mut grid[r][c] = v`, `mut p.xs[i] = v`): not built yet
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

5. **A law's proof** (`by ?hole`, `by { … }`) is not built: the script leaves the four proof holes of `lex`'s laws out.

## Core

6. **`all` over a range**: `all(0..len(xs), i -> xs[i] >= 0)` (`lex`: four invariants and refinements). `Range[Int]` has no `all`.
7. **`chr`**: the text of one code point (`lex`, `state`: five calls). Core has `String.from_code_point(_point) -> Option[String]`; the lab's `chr` gives the text itself.
8. **`debug` of a `String`**: the text as a string literal (`dump`, `infer`: three calls). `String` has no `debug`.

## What the lab code needed, and the script does

- Modules that import each other (`parse_expressions`, `parse_types`, `parse_patterns`, `parse_statements`) are one module, `parse_expressions` (SPEC.md 5.7).
- An argument that overlaps a `mut` argument of its call is bound first (SPEC.md 6.11), in a local named for the parameter it fills.
- `AtComptime` keeps its name: `tree` already has the member `Comptime { value }`.
