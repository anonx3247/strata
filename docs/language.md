# The language as built

[SPEC.md](../SPEC.md) is the language; this page is what the compiler accepts today, in short, with the cost of each part. Every example here is checked by `strata check`. The guide with more prose is [strata-lang.dev/docs](https://strata-lang.dev/docs/).

## Packages and modules

A package is a folder with a `strata.toml`:

```toml
[package]
name = "hello"
```

Each `NAME.strata` file is the module `NAME`; a folder is a module through its `module.strata`, and its other files are its submodules (`geometry/shapes.strata` is `geometry.shapes`). Folders and packages form no cycles. Module files are text, in one canonical form that `strata fmt` prints. Other packages come in through `[dependencies]`.

The program starts at `main` in the module `main`:

```strata
use std.io.Console

fn main(cap console: Console) {
  console.print("hello, world")
}
```

## Values and types

`x := 3` declares an immutable variable, `mut x := 3` a mutable one; `x: Int = 3` gives the type. A top-level `let` is a constant. Names can't be shadowed.

- `Int` is an integer of any size, `Real` an exact rational (a decimal literal is a `Real`). Machine integers `s1` to `s128` and `u1` to `u128`, `usize`, and the floats `f16`, `bf16`, `f32`, `f64` compile to machine arithmetic; an operation out of range panics, so each is an obligation for `verify`.
- `[]T` is a list, `[..]T` an array of fixed length, `[n]T` an array of a length known while compiling, held inline. `Dict[K, V]` and `Set[T]` are hash tables. `mut groups.entry(key, or: []).push(x)` changes a key's value where it is, adding it first when it is missing.
- Records are named; fields are private to their module unless `pub`, and may have defaults.
- Sums list members: records, wrappers and atoms. `match` must cover every member.
- `distinct type` makes a new type over the same values; `where` refines one.

```strata
type Shape =
  | Circle { r: f64 }
  | Square(f64)
  | Empty

fn area(_shape: Shape) -> f64 {
  match _shape {
    Circle { r } => 3.14159 * r * r,
    Square(side) => side * side,
    Empty => 0.0,
  }
}

distinct type Meters = f64

type Positive = Int where it > 0
```

A heap value (a list, a string, a record holding them) is reference counted: a copy costs an increment, a change to a value held twice copies it first. The compiler changes a value held once in place, with no counting. Records of up to four plain words are held in place, not on the heap.

## Functions

Arguments are named at the call, unless the parameter's name starts with `_`, or the variable passed has the parameter's name. A parameter changed by the function is `mut`, and so is the argument at the call. A function is generic over `[T]`, with bounds `[T: Ord]`; each type it is called with gets its own compiled copy. Its type and value arguments are inferred from the arguments and the expected type, or written after its name in parameter order, `zeros[4]()`, `copies[f64, 2](element: 0.5)`; any left out at the end are inferred.

```strata
fn smaller[T: Ord](left, right: T) -> T {
  if left < right {
    left
  } else {
    right
  }
}

fn push_twice(mut items: []Int, item: Int) {
  mut items.push(item)
  mut items.push(item)
}
```

## Errors

A failure is a value. `T ! E` is a result, `T?` an option. After a call, `!` passes an error up and `?` a `None`; `except` and `or` give a fallback. A panic (an index out of range, an overflow, a failed check) ends the program, or a supervised task.

```strata
type Failure =
  | Empty
  | Negative { value: Int }

fn checked(_value: Int) -> Int ! Failure {
  if _value < 0 {
    return Negative { value: _value }
  }
  if _value == 0 {
    return Empty
  }
  _value
}

fn doubled(_value: Int) -> Int {
  (checked(_value) except 0) * 2
}
```

## Contracts and laws

A contract lists methods, and laws its impls must keep. `requires` and `ensures` state a function's pre- and postconditions; `it` is the result. A law outside a contract is a theorem. [verification.md](verification.md) says how they are proven.

```strata
fn clamp(_x, low, high: s64) -> s64
  requires low <= high
  ensures low <= it && it <= high {
  if _x < low {
    low
  } else if _x > high {
    high
  } else {
    _x
  }
}

contract Measured {
  fn area(self) -> Int
}

type Tile = { side: Int }

impl Measured for Tile {
  fn area(self) -> Int {
    self.side * self.side
  }
}

fn total[T: Measured](_shapes: []T) -> Int {
  mut sum := 0
  for shape in _shapes {
    sum += shape.area()
  }
  sum
}
```

## Capabilities

What touches the outside of the program is a capability (`Console`, `Files`, `Net`, `Process`, `Clock`), a contract passed as a `cap` parameter, so a signature shows what a function can reach. `main` receives the real ones; a test receives mocks.

## Tasks

`scope { … }` waits for every task spawned in it. `spawn` starts a task and gives a `Task[T]`; `await` gives its value. Channels (`channel()`, `channel(capacity: n)`) give a `Sender` and a `Receiver`; a `for` over a receiver ends when every sender is closed. `select`, `race` and `supervised spawn` are built; std.actor gives actors.

Tasks run on one carrier thread per core, which may switch tasks at loop back edges and at the entries of recursive functions, so a task costs a small stack and no thread. A blocking call (a `blocking` extern, a lookup) runs on a helper thread, and I/O waits through the carrier's poller.

```strata
fn sum(_numbers: []Int) -> Int {
  mut total := 0
  for number in _numbers {
    total += number
  }
  total
}

fn total(left: []Int, right: []Int) -> Int {
  scope {
    a := spawn sum(left)
    b := spawn sum(right)
    await a + await b
  }
}
```

## Memory

- `mut a := arena()`, then `a (inputs) { … }`: allocations inside go to the arena's pages, freed at once when it closes (`mut a.close()`); the value that leaves is built in the outer heap, with no copy.
- `p { … }`: allocations inside are made by the allocator `p`, such as a `pool()` or a type of your own that implements `Allocator`. See [allocators.md](allocators.md).
- `frozen (value) { … }`: the value can't change inside, so tasks share it without counting.
- `Owned[T]`: one holder, handed on with `move`; sent to a task with no copy.
- `Ref[T]` and `Weak[T]`: a shared value changed through `mutate`, seen by every holder.

## Compile time and C

Constants (`let`) are evaluated while compiling, and so are type functions: a type is a value there, so a `type` can compute a new type from another's fields (`examples/run/type_functions`). `extern c fn` declares a C function, with contracts the caller must meet; `strata bind-c HEADER` writes the declarations of a header.

A package links C libraries named in strata.toml's `[native]` (`link = ["m"]`, passed as `-lm`). `[native]` compiles no sources: build the package's own C or Objective-C into a library first, with a Makefile or the like.

```strata
extern c pure fn labs(_number: s64 where it >= 0) -> s64 where it >= 0
```

## Tests

A `test` block runs under `strata test`, with mock capabilities. Prefer laws and contracts: a test checks the cases written, a proof every case.

```strata
fn double(_value: Int) -> Int {
  _value * 2
}

/// Doubling adds a number to itself.
test doubling {
  assert double(3) == 6
}
```

## Keywords

A keyword is never a name: a variable, parameter or function named like one is refused, and the error says what the keyword is for. The list is `keyword_text` in `compiler/syntax/token.strata`; `keyword_use` there gives each one's group.

| For | Keywords |
|---|---|
| definitions | `fn` `type` `distinct` `contract` `trait` `impl` `test` `integration` `law` `lemma` `extern` `pub` `use` `as` `mock` `derive` `derived` `let` |
| marks on a function | `with` `blocking` `pure` `noalloc` `ghost` |
| marks on a parameter, argument or variable | `mut` `cap` `move` |
| control flow | `if` `else` `match` `while` `for` `in` `loop` `return` `break` `continue` `assert` `dbg` `except` `or` `is` |
| values | `true` `false` `self` `Self` `it` `old` |
| tasks | `spawn` `scope` `await` `select` `race` `supervised` |
| contracts | `requires` `ensures` `holds` `invariant` `decreases` `modifies` `where` |
| proof steps | `assumed` `by` `assume` `calc` `simplify` `once` `unfold` `witness` `arithmetic` `nonlinear` `bits` `compute` `auto` |

A name may end in `_` to use a keyword's spelling: `compute_`.

## Not built yet

The larger gaps:

- std: `derive CommandLine` reads a program's options (std.cli; `main` may take them as a parameter); json, toml, regex, unicode, sqlite, orm and agent are planned; web pages through `serve_app` later.
- Foreign code other than C: the Rust, Python and TypeScript importers.
- The tools of SPEC.md section 14 beyond the commands in [tools.md](tools.md): `history`, `diff`, `move`, `new`, `revert`, an LSP.
- Platforms: macOS on Apple silicon only.
