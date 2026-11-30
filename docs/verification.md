# Verification

`strata verify` proves a program's contracts with an SMT solver. It runs each counterexample the solver finds to confirm it, and fuzzes whatever it can't prove. It also reports whether each function terminates. The examples below come from [`examples/math.strata`](../examples/math.strata), each followed by the output of `strata --file examples/math.strata verify --checks`.

Each function gets one of these results:

| | result | meaning |
|---|---|---|
| `✓` | proven | the solver proved every check |
| `~` | fuzzed | some checks couldn't be proven, and generated inputs found no failure. Each unproven check gives the reason |
| `✗` | failed | a counterexample, from the solver (confirmed by running it) or from the fuzzer |
| `○` | incomplete | the function still has a hole |

## Refinements

A refinement is a type with a constraint. Every place where a value must satisfy one (a result, an argument, a field, an assignment) is a check.

```rust
type Digit = Int where 0 <= it && it <= 9

/// Wrong: a digit plus one isn't always a digit.
fn next_digit(d: Digit) -> Digit {
  d + 1
}
```

```text
✗ next_digit               Refinement violation (found by the solver)
    input:   9
    result of `next_digit`: 10 does not satisfy `Digit` (where 0 <= it && it <= 9)
```

The solver found `d = 9`, and running `next_digit(9)` confirmed it. A counterexample is reported only after it fails when run.

## Refinements and contracts

A parameter's refinement behaves like a `requires`: it is assumed on entry and checked for each argument at the call. A result's refinement behaves like an `ensures`: it is proven at each `return` and assumed by callers. A fact about one value is therefore written as a refinement, and contracts are for facts that relate values (`requires lo <= hi`, `ensures it >= price`). `strata check` warns about a `requires` that names one parameter, an `ensures` that names only `it` (or only one element of a tuple result), and a refinement that names another parameter. `strata fix` rewrites each one (see [the language](language.md#refinements-and-contracts-one-way-each)). The rewrite doesn't change any verdict, since the same checks are made in their new places.

A callee's contract is what a caller knows of the call. `let n: Natural = abs(y)` with `fn abs(x: Int) -> Int where it >= 0` needs no check, and a function whose facts say which variant it gives (`ensures (it is Some) == d.contains(k)`) lets a `match` on its call leave out the arms the facts rule out where the caller knows the condition (`if d.contains(k) { match lookup(d, k) { Some(v) => v } }`): `verify` proves that some arm matches. When the checker can decide the condition from the arguments' types (`o is Paid`), it narrows the call itself (see [the language](language.md)). Either way the callee's contract is relied on, so it is checked when the callee returns until it is proven.

Named results (`-> (q: Natural, r: Natural)`) are the tuple's elements in an `ensures`. `verify` reads `q` as `it.0` and `r` as `it.1`, and reports a broken `ensures` in those terms (`ensures it.0 * b + it.1 == a`).

## Values before and after: `old`

A `mut` parameter, or `mut self`, changes during the call, so an `ensures` about it relates two values. In the clause, its name means its value when the function returns, and `old e` means `e` evaluated when the function started ([the language](language.md#refinements-and-contracts-one-way-each)). `verify` saves the parameters' initial values and proves the clause at every exit. At a call, it reads the callee's `ensures` with the arguments' values before the call for `old` and the callee's final values for the rest, so callers can build on it:

```rust
fn bump(mut n: Int)
  ensures n == old n + 1 {
  n += 1
}

fn bump_twice(mut n: Int)
  ensures n == old n + 2 {
  bump(mut n)
  bump(mut n)
}

fn push_positive(mut xs: List[Int], x: Int)
  ensures len(xs) == old len(xs) + 1 {
  if x > 0 {
    xs += [x]
  }
}
```

```
✓ bump                     proven (1 check)
✓ bump_twice               proven (1 check)
✗ push_positive            Ensures violation (found by the solver)
    input:   [], 0
    postcondition of `push_positive` violated: ensures len(xs) == old len(xs) + 1 (before: len(xs) = 0, after: len(xs) = 0) (stack: push_positive)
```

Trait method contracts work the same way. Given `fn incr(mut self) ensures self.total() == old self.total() + 1` in a trait `Counter`, a generic `fn incr_twice[C: Counter](mut c: C) ensures c.total() == old c.total() + 2` that calls `mut c.incr()` twice is proven. A method known only by its contract is assumed to return the same result for the same values.

When an `ensures` with `old` remains a run-time check, the program evaluates each `old e` on entry and keeps it until the check, so a failure can show both values. Keeping the value forces an in-place update of it to copy, so this happens only for checks that `verify` didn't prove.

## Trait models

A trait's `model` ([the reference](language-reference.md#traits)) is the abstract state its contracts describe. Each implementation defines it for its type with `model name = e`. `verify` proves two things separately:

- **Each implementation** meets the trait's contracts, with the model replaced by its definition. `MemDb.save` is proven to make `self.all` equal to `old self.all.with(id, o)`. An implementation that keeps only the last saved order (`model orders = match self.last { Some((k, o)) => Dict { k: o }, None => Dict {} }`) is refuted with a counterexample: one order already stored, a second one saved, two entries before and one after.
- **Code that uses the trait** reasons only through the model. A model is an unknown value of its type and a function of the trait value it is read from. The same value gives the same model wherever it came from, for example the joined branches of an `if`, or `old db` when nothing changed it. The model is constrained by the invariants and the methods' contracts. `fn ship(mut db: Db, id: Int) -> Result[(), String]`, which looks up the order and saves it as shipped, is proven to ensure `match old db.orders.get(id) { Some(o) => it is Ok && db.orders == (old db.orders).with(id, Order { ..o, shipped: true }), None => it is Err && db.orders == old db.orders }`.

A trait's `invariant` refines the model of every implementing type. A value of the trait's type carries it as a refinement: a function taking `db: Db` knows it, and the new value of a `mut` argument is assumed to satisfy it. Each implementation's methods assume it for `self` and other `Self` parameters. They must preserve it in a `mut self` method and establish it for a result of type `Self`. A trait's `ensures` is proven in each `mut self` method.

A contract that names a model is checked like any other. A proven one is left out of the compiled code. One that `verify` doesn't prove is fuzzed and stays a run-time check, which computes the model (the implementation's `model` definition) before and after each call: `std.sqlite`'s `rows` reads every table's keys. Prove it, or write it `assumed` to trust it instead.

## Laws of statements and shared traits

A law can be a sequence of calls that ends in the condition that must hold ([the reference](language-reference.md#traits)). `verify` checks it for each implementation as a function whose body is the law and whose result must be `true`. Its `Self` parameters are assumed to meet the trait's invariants, and the calls go through the implementation's methods.

In `tests/cases/cli-shared_traits_and_laws`, a queue of task ids (`model pending: Set[Int]`, `model claimed: Set[Int]`) has an in-memory implementation. `verify` proves `enqueue_once` (enqueuing twice adds once) and `no_double_claim` (claiming twice succeeds at most once), and refutes `claim_after_enqueue` with the values and the steps:

```text
✗ law claim_after_enqueue for MemQueue Law violation (found by the solver)
    input:   MemQueue { waiting: Set[Int] {}, taken: Set[Int] { 21 } }, 21
    law `claim_after_enqueue` does not hold for `MemQueue` with q = MemQueue { waiting: Set[Int] {}, taken: Set[Int] { 21 } }, id = 21: after mut r := q; mut r.enqueue(id); mut r.claim(id)
```

Callers can't use proven laws as facts. Code that uses the trait sees only its contracts and invariants.

The queue is a `shared trait`, used by many workers at once. Its invariants hold under every interleaving, because each method is one atomic step that preserves them from any state where they hold. For calling code, each call on a shared value starts from a model that may be any value the invariants allow, as if another worker had just acted. As a result:

- `fn added(mut q: Queue, id: Int) -> Int where it == 0 || it == 1`, which uses only the results of two `enqueue` calls, is proven.
- `fn enqueued_now(mut q: Queue, id: Int) -> Int ensures q.pending.contains(id) || q.claimed.contains(id)` is proven, since what the last call ensures holds until the next call on `q`.
- `fn second_adds_nothing(mut q: Queue, id: Int) -> Int where it == 0`, which relies on the first `enqueue`'s effect during the second, is not proven. The reason says why: "`q` when `enqueue` is called: `Queue` is shared, so another worker may have changed it since the last call (only the trait's invariants are known)".

Inside an implementation, a call on its own field (`self.db`) keeps its facts, because the method is a single step. `check` enforces this: at most one call per path may change the outside state (see [the reference](language-reference.md#traits)). A value of a concrete implementing type (`MemQueue`) is not shared, and its code runs alone.

## Recursion and termination

```rust
/// n! is never 0.
fn factorial(n: Natural) -> Positive {
  if n == 0 { 1 } else { n * factorial(n - 1) }
}
```

```text
✓ factorial                proven (2 checks)
    proven:  argument `n` of `factorial`: Natural
    proven:  result of `factorial`: Positive
    terminates: `n` goes down on every recursive call and is never negative there
```

The recursive call is checked against `factorial`'s own contract. `n - 1` is a `Natural` there, since `n != 0`, and the result is `Positive` because both `n` and the recursive result are. Termination needs a measure: a number that decreases on every recursive call and is never negative. The verifier finds one by trying each integer parameter, each list's length, and the differences in the function's comparisons:

```rust
fn gcd(a: Natural, b: Natural) -> Natural
  ensures a > 0 || b > 0 ==> it > 0 {
  if b == 0 { a } else { gcd(b, a % b) }
}
```

```text
✓ gcd                      proven (5 checks)
    proven:  no division by zero
    proven:  argument `a` of `gcd`: Natural
    proven:  argument `b` of `gcd`: Natural
    proven:  result of `gcd`: Natural
    proven:  ensures a > 0 || b > 0 ==> it > 0
    terminates: `b` goes down on every recursive call and is never negative there
```

When no single number decreases, a pair compared lexicographically may, as in Ackermann's function:

```rust
fn ackermann(m: Natural, n: Natural) -> Positive {
  if m == 0 {
    n + 1
  } else {
    if n == 0 { ackermann(m - 1, 1) } else { ackermann(m - 1, ackermann(m, n - 1)) }
  }
}
```

```text
✓ ackermann                proven (7 checks)
    terminates: the pair (`m`, `n`), compared in order, goes down on every recursive call and is never negative there
```

## Loops

A `for` loop over a list always terminates. In this example, every assignment must keep `total` a `Natural`, its declared type:

```rust
fn triangle(n: Natural) -> Natural {
  mut total: Natural = 0
  for i in 1..=n {
    total += i
  }
  total
}
```

```text
✓ triangle                 proven (3 checks)
    proven:  `let` annotated `Natural`
    proven:  assigning `total`: Natural
    proven:  result of `triangle`: Natural
    terminates: no recursion, and only `for` loops
```

**How a loop is verified.** The variables a loop changes are given arbitrary values of their declared types, and one pass is checked from that state.

- After a `while`, the state is that state with the condition false, or the state at one of its `break`s, where the condition may still be true.
- A `loop` exits only at a `break`. Without one, the code after it is unreachable.
- After a `for`, the variables it changed have arbitrary values of their types.
- A pass ends at the end of the body or at a `continue`, and what must hold after a pass is checked at each.

A `while` loop terminates when a bound derived from its condition decreases on every pass. A property that must hold after a loop usually needs a loop invariant, a fact true at the head of the loop every time.

**Invariants derived from the code.** The verifier first reads invariants off the loop's code, as a compiler finds induction variables. They hold by construction, so they are assumed without a search. `x₀` is `x`'s value on entry:

- An integer that every pass changes by the same amount on every path, including at a `continue` (`i += 1`, `j -= 2`), is an induction variable. Two of them keep a linear relation, such as `i - j == i₀ - j₀` or `2 * i - j == 2 * i₀ - j₀`.
- An integer that every assignment in the loop only increases keeps `x >= x₀`, through branches and inner loops. The amount can be a literal or a length (`len`, `byte_len`). It is the other way round for one that only decreases.
- With `while i < n`, where the loop doesn't change `n` and `i` goes up by at most 1 a pass, `i <= n` holds if it holds on entry. One question to the solver checks that. If the answer is no, `i <= n || i == i₀` holds anyway. `<=`, `>`, `>=` and `!=` are handled the same way.
- A variable given only literals (or itself) is one of them or its value on entry. One given only values of at least `l` (literals, lengths, itself plus a non-negative amount) keeps `x >= l` if that holds on entry, and the same goes for an upper bound.
- A list, dict or set that the loop only pushes to or inserts into doesn't get shorter (`len(xs) >= len(xs₀)`). One that it only pops or removes from doesn't get longer.

A variable that the loop doesn't change keeps its value without any invariant. A place passed `mut`, assigned a value of another form, or named again by a binding inside the loop gets none of these facts. Neither does a sized integer, since sized integers wrap. The same facts hold at the head of a `for` and a `loop`.

**A `for` over a list keeps its function's `ensures` over the elements visited.** When an `ensures` is about a variable the loop changes (the one the function returns), each `ensures` holds at the head of every pass with the elements visited so far in place of the list: `ensures it <= len(xs)` becomes `n <= len(xs[..k])` after `k` passes, `ensures all(xs, x -> it.contains(x))` says every visited element is a key. Those that hold on entry and that one pass keeps are assumed (no other candidate is tried, and nothing is written). This covers results built from the elements: counts, filtered or mapped lists, dicts filled per element, `all` / `any` flags, and sums (`sum(xs)`, `sum(xs.map(f))`: the element a pass visits steps the list's prefix sum). With `enumerate(xs)` the visited part is that of `xs`. Not yet: an `ensures` that calls a function, and `ensures` comparing whole lists or counting through `filter` (`it == xs.filter(p)`, `it == len(xs.filter(p))`), which the solver's model of lists doesn't follow.

```rust
fn total(xs: List[Int]) -> Int
  ensures it == sum(xs) {
  mut s := 0
  for x in xs {
    s += x
  }
  s
}
```

```text
✓ total                    proven (2 checks)
    proven:  ensures it == sum(xs)
    proven:  invariant of `for … in xs`: it == sum(xs) (it = s) over the elements visited (derived)
```

**`verify` searches for nothing.** `verify` and `build` use only the derived invariants and the `invariant` clauses written in the code, so a verdict depends on the code alone, and a run asks the solver nothing it didn't ask the time before. A check in or after a loop that these don't prove (an index, an `ensures`, an overflow, a written `invariant`) is fuzzed, and the result says which loop and variable it is about and how to go on:

```rust
fn isqrt(n: Natural) -> Natural
  ensures it * it <= n {
  mut r: Natural = 0
  while (r + 1) * (r + 1) <= n {
    r += 1
  }
  r
}
```

```text
~ isqrt                    fuzzed: 200 cases, 0 discarded by `requires`; 4 of 5 checks proven
    not proven: ensures it * it <= n: the solver found a possible counterexample: n = 0, but running it did not fail; after `while (r + 1) * (r + 1) <= n`, no invariant bounds `r`: write one, or run `strata fix isqrt` to search for one
```

The loop named is the latest one before the check (or around it) that changes a variable the check names; for an `ensures`, the variable the body ends with counts. A check that names no variable, such as `index in range`, names the loop it is in. A loop whose bound isn't shown to go down says the same (`may not terminate: …; write an `invariant` or a `decreases` for it, or run `strata fix NAME` to search for an invariant`).

**The search runs where code is written.** `strata edit` searches the loops of the functions it changes, and `strata fix NAME` searches on demand, for code written some other way (by `edit --no-search`, a merge, another tool). The search runs only in a function with a check failing in or after a loop with the derived invariants (or a loop not shown to end), and writes what it finds into the code as `invariant` clauses, with a warning (`fixed:` from `fix`):

```text
warning: in `isqrt`: added `invariant r * r <= n` to `while (r + 1) * (r + 1) <= n` (found by search)
```

```rust
  while (r + 1) * (r + 1) <= n
    invariant r * r <= n {
    r += 1
  }
```

`verify` then proves the written invariants, and `isqrt` with them. The search uses these candidates:

- the condition's comparisons made non-strict (`i < n` gives `i <= n`, which still holds after the last pass)
- the function's `ensures`, about the variable it returns
- its `requires`
- each integer the loop changes, compared with its value on entry, with 0, with the integer parameters, and with the other integers the loop changes

At first only the candidates that name a variable of the failing checks or of the loop's condition are tried. All of them are tried only if a check still fails. Candidates that can be false on entry are dropped. Then one pass runs from any state where the remaining candidates, the derived invariants and the condition hold. Candidates that can be false after the pass (at the end of the body or at a `continue`) are dropped. This repeats until a pass drops nothing. The remaining candidates hold on entry and after every pass. Facts already given by the declared types are omitted. Of those, only the fewest that prove as much are written: each is left out while the function proves as many checks without it. And they are written only if, once written, `verify` proves them without a search (else a note says they aren't written).

An invariant that nothing derives and no candidate states, such as the closed form of a sum, isn't found. The check stays fuzzed, unless the loop states the invariant. An `invariant e` clause goes on its own line between the loop's header and its body, like a function's `requires`. It is proven on entry and after every pass, including at each `continue`, and then assumed at the head together with the derived invariants, since each may depend on the others:

```rust
fn triangle_closed(n: Natural) -> Natural
  ensures 2 * it == n * (n + 1) {
  mut total: Natural = 0
  mut i: Natural = 0
  while i < n
    invariant 2 * total == i * (i + 1) {
    i += 1
    total += i
  }
  total
}
```

```text
✓ triangle_closed          proven (10 checks)
    proven:  `let` annotated `Natural`
    proven:  `let` annotated `Natural`
    proven:  invariant `2 * total == i * (i + 1)` on entry to `while i < n`
    proven:  assigning `i`: Natural
    proven:  assigning `total`: Natural
    proven:  invariant `2 * total == i * (i + 1)` after a pass of `while i < n`
    proven:  result of `triangle_closed`: Natural
    proven:  ensures 2 * it == n * (n + 1)
    proven:  invariant of `while i < n`: i >= i₀ (derived)
    proven:  invariant of `while i < n`: i <= n (derived)
    terminates: `while i < n` ends: `n - i` goes down on every pass
```

How the invariants found are written:

- All of a run's invariants are written in one change. Only the module files of the changed definitions are re-encoded, since an `invariant` clause changes no signature and the search has just proven it. Only clauses that print as Strata and read back as the same tree are written. A function's loops and an implementation's methods' are written; a `for` over a list is searched with an index the code doesn't have, so what its search finds can't be written: its checks say so, and suggest a `while` over the indexes, which `strata fix` can search.
- In a package opened from its folder, the change is logged in `strata.log` as made by `edit` or `fix` (`"by":"edit"`) and committed, like the edit. With `--file`, it is written the way `--file F edit` writes.
- Only the program being edited is written. std and core are never written when they are dependencies.
- An invariant that refers to a variable's value before the loop (`x₀`) is written without new syntax. If neither the loop nor the statements since change the variables of the expression the variable was last set to, that expression is used: with `mut end := n` before the loop, the invariant is `invariant end <= n`. Otherwise a binding is added just before the loop, with a name distinct from the function's names (`start_i := i`, then `invariant i >= start_i`). The warning says so: ``added `invariant i >= start_i` to `while …` and `start_i := i` before it``.
- When nothing is found, the edit says which checks still fail: ``warning: in `f`: not proven: …``.
- Inside a loop with written invariants, the search asks only within a single proof's budget: 0.5M units per question, stopping at the first unanswered one.

**One search budget per run.** All of an edit's or a `fix`'s searches, for termination and for checks, draw on one pool of solver resource units, which are deterministic, unlike time: 2,000M units. Most functions need no search, so a run takes far less. Once the pool is used up, the loops not yet searched are reported:

```text
note: `quoted_end`: the invariant search budget was used up before `while …` was searched: write an `invariant` for that loop, or run `strata fix quoted_end` again (this run's budget was 2000M solver resource units)
```

`verify --show-searches` lists what each loop's search cost and found; as `verify` searches nothing, it lists nothing.

A written invariant is also checked at run time at the loop's head: on entry, after every pass and `continue`, and when the loop ends normally. It isn't checked at a `break`, whose state it doesn't have to describe. `for` and `loop` accept invariants too. A `for` loop's invariant can't name the loop variable, because it must hold before the first element and after the last, where the variable has no value.

Termination is never assumed. Whether the Collatz sequence always reaches 1 is an open problem, so this loop's termination stays unproven:

```rust
fn collatz_steps(n: Positive) -> Natural {
  mut x: Positive = n
  mut steps: Natural = 0
  while x != 1 {
    if x % 2 == 0 { x /= 2 } else { x = 3 * x + 1 }
    steps += 1
  }
  steps
}
```

```text
✓ collatz_steps            proven (6 checks)
    may not terminate: the loop `while x != 1`: no bound was shown to go down (tried `x - 1`, `1 - x`)
```

Its checks are proven, since every assignment keeps `x` a `Positive`; only termination is unknown. Marking a function `terminates` assumes termination, and the result reports it as assumed.

A loop with no single decreasing bound is still handled when its measures are bounds from its condition or from the comparisons its body tests. They are tried alone, then in pairs compared lexicographically (the first decreases, or it stays the same and the second decreases):

```rust
fn grid(n: Int, m: Int) -> Int {
  mut i := 0
  mut j := 0
  mut count := 0
  while i < n {
    if j < m {
      j += 1
      count += 1
    } else {
      i += 1
      j = 0
    }
  }
  count
}
```

```text
    terminates: `while i < n` ends: the pair (`n - i`, `m - j`), compared in order, goes down on every pass
```

Otherwise the measure can be written as a `decreases` clause: on a `while` or `loop`, on its own line between the header and the body (like `invariant`), or on a recursive function next to `requires`. It is an `Int` expression, or a tuple of them compared lexicographically, and must be non-negative where it decides termination. `verify` proves that it decreases at the end of every pass, or at every recursive call, and uses it for termination. Where it isn't proven, it is checked at run time, so a wrong measure stops the program with a fault instead of looping forever. A counterexample is confirmed by running it:

```rust
fn drain(a0: Natural, b0: Natural) -> Int {
  mut a := a0
  mut b := b0
  mut steps := 0
  while a + b > 0
    decreases (a, b) {
    if a > 0 {
      a -= 1
      b = b0
    } else {
      b -= 1
    }
    steps += 1
  }
  steps
}

fn walk(a: Natural, b: Natural) -> Int
  decreases (a, b) {
  if b > 0 {
    1 + walk(a, b - 1)
  } else if a > 0 {
    1 + walk(a - 1, 3)
  } else {
    0
  }
}
```

```text
    proven:  decreases `(a, b)` after a pass of `while a + b > 0`
    terminates: `while a + b > 0` ends: its `decreases (a, b)` measure goes down on every pass
    proven:  decreases `(a, b)` at a call of `walk`
    terminates: its `decreases (a, b)` measure goes down on every recursive call and is never negative there
```

With `decreases (b, a)` instead, and `b = b0 + 1` where `a` decreases, the pass that lowers `a` raises `b`:

```text
✗ drain                    Assert violation (found by the solver)
    input:   1, 0
    decreases failed: `(b, a)` did not go down in a pass of `while a + b > 0` (before: 0, 1, after: 1, 0) (stack: drain)
```

## Lists

The verifier tracks a list's length and how its elements were produced, so it can prove that every element satisfies a property:

```rust
fn positive_squares(xs: List[Int]) -> List[Positive] {
  [x * x for x in xs where x > 0]
}

fn is_prime(n: Int) -> Bool
  ensures it ==> n >= 2 {
  n >= 2 && all(2..n, d -> n % d != 0)
}

fn primes(limit: Natural) -> List[Int where it >= 2] {
  (0..=limit).filter(is_prime)
}
```

```text
✓ positive_squares         proven (1 check)
✓ is_prime                 proven (2 checks)
    proven:  no division by zero
    proven:  ensures it ==> n >= 2
✓ primes                   proven (1 check)
```

The comprehension keeps the positive elements (a `filter`) and squares them (a `map`), so the results stay positive. In `is_prime`, every `d` in `2..n` is at least 2, so `n % d` never divides by zero. `primes` keeps only numbers that passed `is_prime`, whose contract says they are at least 2. Facts about every element can also come from a contract:

```rust
fn first_or_one(xs: List[Int]) -> Positive
  requires all(xs, x -> x > 0) {
  match xs {
    [x, ..] => x,
    [] => 1,
  }
}
```

```text
✓ first_or_one             proven (1 check)
```

Positions are tracked too. `xs[k]`, slices, `+`, `push`, `reverse` and list literals preserve which element is where, so a property relating neighbouring elements can be stated and preserved:

```rust
type Sorted = List[Int] where all(1..len(it), i -> it[i - 1] <= it[i])

fn tail(xs: Sorted) -> Sorted
  requires len(xs) > 0 {
  xs[1..len(xs)]
}

fn add_max(xs: Sorted, x: Int) -> Sorted
  requires len(xs) == 0 || xs[len(xs) - 1] <= x {
  xs + [x]
}

fn add(xs: Sorted, x: Int) -> Sorted {
  xs + [x]
}
```

```text
✓ tail                     proven (1 check)
✓ add_max                  proven (1 check)
✗ add                      Refinement violation (found by the fuzzer)
    input:   [-952, 0, 1000], -676
    result of `add`: [-952, 0, 1000, -676] does not satisfy `Sorted` (…)
```

**How lists are encoded.**

- An element of a list with a checked type is modelled as a function of its position. Its integers, strings and booleans are SMT functions of the position, so equal positions hold equal elements. A list inside an element (a record field) is a function of both positions.
- `all(xs, p)` and `all(lo..hi, i -> …)`, once known, become a fact quantified over positions, which applies to the elements the code reads.
- A counterexample with a non-empty list shows up to 6 elements. The first elements of the parameters' lists are created with the function and requested when the model has a non-empty list.
- Nested quantified facts are encoded by polarity. An example is a conversation where every tool result answers a call in some earlier message: `all(0..len(it), i -> … any(0..i, j -> any(calls, c -> c == id)))`. An `all` that is only ever known to be true gives its fact for every position. One that is only ever proven gives only what proves it: a position where it fails, or otherwise that it holds. An `any` inside a known `all` therefore becomes a witness position for the outer `all`, never a quantifier inside a quantifier. Appending calls and their results, or appending a result for a call that a `requires` refers to, is proven in milliseconds.
- Not supported: positions after `filter` and `sort`, where only "some element of the list" is known, and a witness shifted by a concatenation in front of it (`a + b` of two such conversations).

## Floats

A `Float` is a double that is never NaN or infinite, so each `+`, `-`, `*`, `/` and `%` on floats is a check that its result is finite. The solver proves or refutes it:

```rust
type Small = Float where abs(it) <= 1000000.0

fn sq(x: Small) -> Float where it >= 0.0 = x * x      // proven: finite, and not negative

fn grow(x: Float) -> Float = x * x                     // refuted: x = 1.7976931348623157e308
```

- A float is an SMT real: the double's exact value, at most the largest double (about 1.8e308) either way. A literal is its double's exact value (`0.1` is 3602879701896397/2^55).
- Each operation is an SMT function of its operands, so the same operation on the same values is the same value. Its result is the exact one rounded: within 2^-53 of it, relatively (plus 2^-1075 for `*` and `/`, which can round into the subnormals), with the exact result's sign, and on its side of each operand's magnitude (rounding is monotone). The floating-point theory is not used: it bit-blasts each operation, which costs far more than the 2M budget of a query.
- The check that a result is finite is exact: a result overflows when the exact one reaches 2^1024 - 2^970 in magnitude (to nearest, ties to even). `x + 1.0` is proven for any `x`; `x * x` is refuted. A proven check compiles to nothing: the operation is the bare `fadd`, which lets LLVM vectorize a sum (`std.array`'s `sum_run_f64`).
- `float(n)` is exact up to 2^53; `abs`, `min`, `max`, `floor`, `ceil` and `round` are exact; `sqrt` is known by bounds (0 at 0, between `x` and 1, at least 1 from 1 on).
- Not known: exact results. `0.1 + 0.2 > 0.3 - 0.0000001` is proven, `x + 0.0 == x` is not.
- Code that adds many floats proves its sums finite with a bound on the elements and a loop invariant that grows with the count (`std.array`'s `sum_run`: `abs(s) <= float(2 * a) * sum_bound()`).

## Laws and written proofs

Some facts are out of the solver's reach on its own: a fact about every tree needs induction, and a query holding a whole function's facts can be too large to answer. A proof can then be written in small steps, each checked alone.

A `law` is a function that exists only for `verify`. Its `ensures` is the fact it proves, from its `requires`, and its body, when it has one, is a written proof. A law is never compiled, and only proofs can call it. A call `name(args)` in a proof checks the law's `requires` where it is called and gives exactly its `ensures`, with the arguments filled in, as one fact.

`verify` closes each obligation by the first rung that applies, and notes it on the verdict's line (`[kernel]`, `[z3 3]`, `[static 1, z3 2]`):

- **A written proof** is checked by the dependent kernel alone, in its steps (docs/kernel-laws.md: `match`, `if`, `simplify`, `unfold`, `arithmetic`, `assert … by`, `lemma`, …). A proof that fails is reported with the step and the goal it left, and the solver is not asked.
- **`auto()`** as the whole proof means "prove this automatically": the kernel's `auto` (simplification and linear arithmetic, by kernel steps) first; if it doesn't close it, the static step, then the solver. The line says which closed it (`[auto: not closed by the kernel; z3 1]`). A solver's answer counts as the solver's, not the kernel's.
- **No proof**: the static step, then the solver, as for any contract.

The kernel's results are cached by the law cache (keyed by the code's keyed hashes, so a rename keeps them); a cached term is checked again by the kernel. The solver's are cached as any verdict. The report's last line counts the obligations by rung: `obligations: 2 kernel, 0 static, 12 z3, 1 fuzzed, 0 refuted, 0 failed proofs, 0 unknown`.

```rust
law double_le(a: Int, b: Int)
  requires a <= b
  ensures a + a <= b + b
```

A recursive law is a proof by induction: a `match` on a parameter, whose arms call the law on the parts their patterns name:

```rust
type Tree =
  | Leaf
  | Node { left: Tree, value: Int, right: Tree }

fn size(t: Tree) -> Int {
  match t {
    Leaf => 0,
    Node { left, right, .. } => size(left) + 1 + size(right),
  }
}

/// A tree's size is never negative: by induction on the tree.
law size_natural(t: Tree)
  ensures size(t) >= 0 {
  match t {
    Leaf => simplify(),
    Node { left, right, .. } => {
      assert size(left) >= 0 by size_natural(left)
      assert size(right) >= 0 by size_natural(right)
      auto()
    },
  }
}
```

The kernel doesn't yet assume a field's refinement (`value: Int where it >= 0`), so a proof that needs one fails there.

`assert e by law(args)` and `assert e by { steps }` use a proof inside a function or a law. `e` is proven in a small query of its own. That query holds the path's conditions and the facts the steps give, and none of the function's other facts. Then `e` is known from there on, as one fact. The steps can be law calls, `assert`s (a plain `assert` step is proven where it is, then becomes a fact of the proof), `lemma` steps, nested `assert … by`, and `if` and `match` case splits. Inside a function, `assert … by` is still the solver's. A loop that adds up the sizes of trees needs the law: plain `verify` sees through `size` only two levels deep. Past those levels `size`'s results are any numbers to the solver, so a model it finds there is no counterexample: a law over `size` with no proof is open ("depends on what `size` gives past the calls unfolded"), not refuted.

```rust
fn total(ts: List[Tree]) -> Int where it >= 0 {
  mut s := 0
  mut i := 0
  while i < len(ts)
    invariant s >= 0 {
    t := ts[i]
    assert size(t) >= 0 by size_natural(t)
    s += size(t)
    i += 1
  }
  s
}
```

```text
✓ size_natural             proven (1 check)  [kernel]
✓ total                    proven (7 checks)  [z3 7]
```

Without the `assert … by`, the invariant `s >= 0` isn't proven after a pass, because the solver knows nothing of `size(ts[i])`.

A contract clause can name the laws it needs: an `ensures`, `requires`, `decreases`, loop `invariant` or `assert` may end in `by auto(law1(args), law2(args), …)`. The laws are for that clause alone. The solver gets each law's `ensures` as a fact, its `requires` checked where the clause is, in the clause's own query and in no other. For an `ensures`, the kernel tries first: the clause is a law of its own (`law strata_ensures_K_of_F(params) requires … ensures p` with `F(params)` for `it`), proven by the kernel's `auto` with the laws as its rewrite rules. So an obligation is closed by the static step, else the kernel, else the solver, and its line says which (`[kernel 1, z3 1]`). The kernel isn't asked for a function with `mut` parameters or named results, nor for the other clauses: they depend on where in the body they are.

```rust
fn doubled(t: Tree) -> Int
  ensures it >= 0 by auto(size_natural(t)) {
  size(t) + size(t)
}

fn total(ts: List[Tree]) -> Int {
  mut s := 0
  for t in ts
    invariant s >= 0 {
    assert size(t) >= 0 by auto(size_natural(t))
    s += size(t)
  }
  s
}
```

A requires's laws are checked at each call, with the arguments for the parameters. `assert e by auto(…)` is a plain `assert`, with the laws' facts: unlike `assert e by law(args)`, its query keeps the function's other facts. `strata view` hides the hints, as it hides the other proof material; `--proofs` shows them, and `strata edit` keeps them.

`verify` says which of a hint's laws a proof didn't use: `unused hint: \`always(3)\` in \`doubled\`'s \`ensures it >= 0\``. Each law's facts hold under a Bool of its own, which the clause's checks assume (`check-sat-assuming`), and the solver's unsat core names those a proof used. A law is reported when every check of its clause was proven by the solver without it; a check the kernel or the static step closed, or that isn't proven, keeps its laws. `strata fix --unused-hints` verifies afresh and removes them; a hint left with no law goes, and `assert e by auto()` becomes `assert e`. The kernel's proof terms aren't read for this yet.

`lemma h: e by law(args)` and `lemma h: e by { steps }` are steps of a proof: in a law's body, or among the steps of an `assert … by`. Like `assert … by`, `e` is proven from the steps alone. The fact is then named `h`, so later steps can use it (`simplify(h)`, or `h` alone as a step that finishes the goal). In the kernel a `lemma` step is a `have` with that name; for the solver it is an `assert … by`. Outside a proof, `check` reports it.

```rust
law double_twice(a: Int, b: Int)
  requires a <= b
  ensures a + a + a + a <= b + b + b + b {
  lemma twice: a + a <= b + b by double_le(a, b)
  arithmetic()
}
```

A chain of facts is a sequence of `assert`s. Each is proven, then known for the ones after it:

```rust
fn chain(x: Int, y: Int) -> Int
  requires x <= y {
  assert x + x <= y + y by double_le(x, y)
  assert y + y == 2 * y
  assert x + x <= 2 * y
  x + x
}
```

`std.lemmas` holds laws about the builtin collections, each proven: the frames of dicts (`frame_with`: writing `k` changes nothing outside the keys `ks` and `k`, `frame_without`, and `frame_grows`: two dicts that are the same outside `ks` are also the same outside `ks` and `k`), and `with_reads`, `with_keeps` and `with_twice`. A loop that writes some keys of a dict proves that the others are left alone:

```rust
from std.lemmas use frame_with, frame_grows

fn zeroed(d: Dict[Int, Int], ks: List[Int]) -> Dict[Int, Int]
  ensures it.excluding(set(ks)) == d.excluding(set(ks)) {
  mut out := d
  mut done := Set[Int] {}
  mut i := 0
  while i < len(ks)
    invariant i >= 0
    invariant out.excluding(done) == d.excluding(done)
    invariant done == set(ks[..i]) {
    k := ks[i]
    assert out.with(k, 0).excluding(done.with(k)) == d.excluding(done.with(k)) by {
      frame_with(out, k, 0, done)
      frame_grows(out, d, done, k)
    }
    out = out.with(k, 0)
    done = done.with(k)
    i += 1
  }
  out
}
```

Proofs are part of the stored code, but `strata view` hides them by default (see [Tools](tools-reference.md#proofs-in-views)). `assert … by`, `lemma` steps and laws compile to nothing. A step that fails to prove is reported like any check (`not proven: assert size(t) >= 0 by …`). A law is proven or it isn't: it is never fuzzed. A counterexample the solver finds is the law's verdict, unless the counterexample depends on something the solver doesn't model; then the law stays open.

## Bugs the solver finds

```rust
/// Wrong: an empty list has no average.
fn average(xs: List[Int]) -> Int {
  sum(xs) / len(xs)
}
```

```text
✗ average                  Runtime violation (found by the solver)
    input:   []
    division by zero (stack: average)
```

## What is proven isn't checked again

A program checks its contracts at run time: `requires`, `ensures`, refined types, `assert`, `invariant` and indexes. Once `verify` has proven a check, `strata build` and `strata run` leave it out of the compiled code, so proven code doesn't pay for it. `build` first verifies whatever changed since it was last verified, using cached results for the rest, so each build is as proven as possible:

```text
$ strata --file t.strata build
verified 3 changed: 3 proven, 0 fuzzed
built t: 7 runtime checks left out (proven by `strata verify`), 0 kept
```

- **Each check counts separately.** A function that `verify` only fuzzed still drops the checks it proved and keeps the others. A function with a counterexample keeps all its checks.
- **Entry checks** (parameter types, `requires`) are proven at each call site. They are dropped when every call proved them: every function that refers to it proved its call, and nothing else refers to it (a contract, a type's refinement, a test, a trait method). If even one caller doesn't prove the call, the checks stay for every caller.
- **Assumptions keep their checks.** A proof may rest on another function's `ensures`, or on code `verify` can't see (outside code, a capability). That function's checks stay unless they are proven themselves, so a broken assumption faults where it breaks.
- **Only proofs of the current code count.** `verify` stores each proof with the function's hash and the hashes of everything it depends on, in the cache (`verify-strata/proofs/`; see the [verification reference](verification-reference.md#caching)). `build` verifies what changed first, and leaves out exactly the checks that verifying these sources proves: earlier runs only save the work, so a build's bytes never depend on what is in the cache. `build --no-verify` keeps every check.
- **`run` doesn't wait for proofs.** If the program changed since it was last verified, it starts immediately with every unproven check, while `verify` runs alongside in a separate, lower-priority process. When `verify` finishes, the program compiled without the proven checks is swapped in while it runs. Each function whose code changed gets the new version, and every later call uses it; a call already in progress finishes in the old version. The verdicts are kept, so the next run starts with the proven code. Notes go to stderr, one at the start and a summary when the program ends:

  ```text
  $ strata run t.strata
  note: verifying alongside: the program starts with every check, and the proven code is swapped in while it runs
  ...
  note: verified alongside (verified 2 changed: 2 proven, 0 fuzzed): 1 function swapped to its proven code while running
  ```

  A check that fails before the proof arrives still fails as a fault, and any counterexample appears in the summary. By default, only a run with stderr on a terminal verifies alongside, so a script reading a program's output leaves no verifier running. `--verify-alongside` forces it, `--no-verify` disables it, and `--wait-for-proofs` verifies first, as `build` does. Calls go through swappable slots only in runs with a verifier alongside. Other runs, and every built executable, call functions directly.
- **`--all-checks`** compiles every check back in (`build`, `run`). The fuzzer and the cross-check always run with every check, because they are how a prover mistake would show up.

Trait methods are covered too; their proofs are stored under `verify`'s names for them (`Money.combine`). A proven division calls the runtime's division without its zero check.

The whole standard library is proven, and the test `std_is_proven` keeps it that way. Its precompiled library leaves out the checks `verify` proves inside its functions: when the library is built (once per std and codegen version, `codegen.output_version`, at first use or by `tools/release.sh`), std is verified, with no fuzzing, and its proofs go to the library's codegen. Verdicts come from the verdict cache when std didn't change, so this takes seconds after the first time. Checks on arguments and `requires` stay at each function's entry, because each calling program proves them or doesn't. A function with entry checks is also compiled without them (`K#unchecked`), and a call whose checks the caller proved calls that copy, both from a program and inside std (`matmul`'s calls of `dot_run_f64`). `--all-checks` compiles std with the program and keeps every check; `STRATA_STD_CHECKS=1` builds the library with every check. Checks that run in C (a string index, `split`'s separator) always remain.

### Assumed contracts: trusted, never checked

An unproven contract remains a run-time check, and some checks cost too much to keep. Examples are an invariant of a whole data structure checked at every call, or a loop invariant that walks a list on every pass and makes the loop quadratic. Writing `assumed` before the clause leaves it to `verify` alone:

```strata
fn execute(mut b: Book, o: Order) -> List[Event]
  assumed requires book_ok(b)
  assumed ensures book_ok(b)
  ensures len(it) >= 1
{
  for l in b.levels
    assumed invariant sorted(b.levels)
  {
    …
  }
}
```

A proven contract is already dropped from the compiled code, so `assumed` only matters for contracts that `verify` doesn't prove. It marks the contract as trusted instead of checked, which is `verify`'s **assumed** level (`≈`), the same level as capability code and `extern c`.

- `verify` handles an assumed contract like any other. It proves it, and the function is then proven, or refutes it with a counterexample, which is a failure. Its checks are marked `(assumed: not checked when the program runs)`. If it is neither proven nor refuted (fuzzed without a failure), the function is reported as assumed rather than fuzzed, naming the contract: `≈ f  assumed: not proven: ensures … (assumed: trusted, never checked when the program runs)`. `--require proven` accepts it, as it accepts other assumed code, and lists it.
- An assumed `requires` is taken as true inside the function and must be proven at its calls.
- The compiled program never checks an assumed contract, proven or not. `strata build` warns about the assumed contracts that `verify` didn't prove (`N assumed contracts aren't proven: …`) and continues.
- `strata run --check-assumed` and `strata test --check-assumed` compile them in, to check them on real runs. The fuzzer always checks them.
- An assumed contract stays a clause. `check` doesn't suggest turning one that constrains a single parameter into a refinement, since refinements are checked at run time.

`strata build` also reports a written contract that remains a costly run-time check: an unproven loop `invariant` (O(n) per pass when it walks a list), or a `requires` or `ensures` that walks a list (`all`, `any`, `sum`, `filter`, a comprehension). It suggests proving the contract or marking it assumed. In the order book benchmark, marking its book-wide invariants assumed reduced a run of 32,000 commands from 18.1 s to 2.5 s.

The [verification reference](verification-reference.md) lists every result, option and setting of `strata verify`.
