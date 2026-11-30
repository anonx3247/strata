# Gaps found in the new compiler while writing the kernel

Each was met with `next0` built from origin/main on 2026-11-30, and worked around as said.

## 1. A tuple pattern with constructors inside is taken to match everything

```strata
type Term =
  | Sort(Int)
  | Variable(Int)

fn main() {
  pair := (Sort(1), Variable(1))
  match pair {
    (Sort(a), Sort(b)) => print_line(f"sorts {a + b}"),
    _ => print_line("other"),
  }
}
```

`next0 check` refuses the last arm: "no value reaches this arm: the arms before it match everything it does". With the arm removed, `check` passes and the lab refuses the emitted text: "non-exhaustive match on `_`: `(Main__Sort, Main__Variable)` is not covered". Worked around with a `match` inside a `match`.

## 2. `!` in a law is refused

```strata
fn half(_value: Int) -> Result[Int, String] {
  if _value % 2 == 0 {
    Ok(_value / 2)
  } else {
    Err("odd")
  }
}

law half_doubles(value: Int)
  requires half(value) is Ok
  holds half(value)! * 2 == value
```

"`return` is written in a function's body (inside a lambda it is not built yet)", then "`Never` is expected, found `Err[_, String]`". SPEC.md's own laws use the form (`lex(s)![i]` in section 1.11). Worked around by giving the law the value as a parameter: `law half_doubles(value, result: Int) requires half(value) == Ok(result) holds result * 2 == value`.

## 3. A list of tuples holding a variant is not a list of tuples holding its sum

```strata
type Named =
  | Name(String)
  | Number(Int)

fn count(_items: List[(String, Named)]) -> Int {
  _items.len()
}

fn main() {
  x := Name("a")
  single: List[Named] = [x]
  pairs := [("a", x)]
  print_line(f"{count(pairs)} {single.len()}")
}
```

"`List[(String, Named)]` is expected, found `List[(String, Name)]`". `[x]` is taken as a `List[Named]`; the tuple in between stops it. Worked around with `x: Named = Name("a")`.

## 4. A refinement is neither proven nor checked

```strata
type Term =
  | Variable(Natural)

fn lowered(_term: Term, _amount: Int) -> Term {
  match _term {
    Variable(index) => Variable(index - _amount),
  }
}
```

`lowered(Variable(0), 5)` gives `Variable(-5)`: nothing checks `Natural` at edit or at run time (section 7.6 says an obligation that isn't proven is checked). The kernel keeps its own range checks (`NegativeLevel`, `UnboundVariable`) and doesn't rely on the types.

## 5. A keyword used as a name gets a message about something else

- `mut scope: List[String] = []` gives "expected `{`, found `:`" (`scope` is the tasks keyword).
- `for law in laws {` gives "expected a pattern, found the keyword `law`", which is right.
- A module file `arithmetic.st` can't be imported: "expected a module's name, found the keyword `arithmetic`". The file itself is read without complaint.

The proof-step keywords (`arithmetic`, `simplify`, `compute`, `auto`, `witness`, `assume`, `unfold`, `calc`, `bits`, `nonlinear`, `once`, `law`, `lemma`, `holds`) are the natural names of a prover's own functions. The kernel's module is `linear_arithmetic`, its steps are the variants `Simplify`, `Decide(Arithmetic)`, …, and a `Simplify`'s flag is `once_only`.

## 6. Nothing runs a `test`

`test` definitions are checked and stored, and `next0` has no command that runs them. The tests are functions that `main` calls, and the `test`s assert the same functions.

## 7. Unused imports

`use names.{Library, show}` with neither used is an error ("the import of `names` is used nowhere"); with one of the two used, the unused name is not reported.

## Not gaps, noted

- `Int` is the lab's 64-bit integer in a built program. The kernel adds and multiplies integer literals with it, so a literal past 2^63 would wrap where SPEC.md's `Int` is unbounded. The kernel is sound for literals in range; it needs the unbounded `Int` before it is trusted.
- A build and run of the package takes about 13 s (the lab compiles the emitted text), of which the proofs take under 2 s.
