# Gaps found in the new compiler while writing the kernel

Round 1's gaps were tried again on the self-built compiler (`next2` of `tools/self-build.sh`, 2026-11-30). Gone: a match on a tuple of values known by their variants, `!` in a law, a list of tuples holding a variant, the message for a keyword used as a name, an unused name in an import list.

## Still there

### 1. A refinement is neither proven nor checked

```strata
type Term =
  | Sort(Int)
  | Variable(Natural)

fn lowered(_term: Term, _amount: Int) -> Term {
  match _term {
    Variable(index) => Variable(index - _amount),
    Sort(level) => Sort(level),
  }
}
```

`lowered(Variable(0), 5)` gives `Variable(-5)` in a program built through LLVM: nothing checks `Natural` at edit or at run time. `kernel_core` keeps its own range checks and doesn't rely on the types.

### 2. Nothing runs a `test` in the ported compiler

`compiler-next/main.st` has no `test` command. `kernel_goals` holds the kernel's goals as a function a `test` asserts, and `next/kernel-check` calls that function from its `main`.

## New

### 3. A proof can't name a trait's law for a bound type parameter

```strata
trait Combine: Eq {
  fn combine(self, _other: Self) -> Self
  law combine_associative(_a: Self, _b: Self, _c: Self)
    holds _a.combine(_b).combine(_c) == _a.combine(_b.combine(_c))
}

law combine_four[T: Combine](_a, _b, _c, _d: T)
  holds _a.combine(_b).combine(_c).combine(_d) == _a.combine(_b.combine(_c.combine(_d)))
  by {
    simplify by combine_associative
  }
```

- `simplify by combine_associative`: "no `combine_associative` is in scope".
- `simplify by Combine.combine_associative`: "`Combine.combine_associative` as a value (key paths and methods as values): not built yet".
- `Combine.combine_associative(_a, _b, _c)` and `_a.combine_associative(_b, _c)`: "`T` is a type parameter with no bound that has a method `combine_associative`".

SPEC.md 8.4 says a proven law is used by name and that a generic law follows from its bounds' laws. The translation puts each law of a bound in the goal's context as a hypothesis, so `simplify` alone uses it; `next/examples/laws` proves `combine_four` that way.

### 4. The self-built compiler's memory

The L0 runtime frees nothing, so a compile's memory is everything it allocated. `next2 check next/compiler-next` takes 4.8 GB and `next2 build` of it 5.9 GB on origin/main (measured with `/usr/bin/time -l`), against the 6000 MB cap `tools/self-build.sh` ran it under. With the kernel's 9 modules in the package the build takes 6.5 GB and the guard killed it at 5 s. The caps of the `next2` and `next3` steps are 7500 MB in this branch; the fix is the runtime's, not a bigger cap.

### 5. `mut` and a value read from the same variable in one call

```strata
mut declared.push((f"item{len(declared)}", element))
```

"a `mut` argument can't overlap another argument of the call: bind the other value first". The rule is SPEC.md's; the message could name the value (`len(declared)`) it means. Worked around with `place := len(declared)`.

### 6. A proof step with a list of laws can't be a match arm's body

```strata
match _form {
  _ => simplify by through_all_identity, through_statements_identity,
}
```

"expected an expression, found `}`": the arm's `,` is read as one more law. SPEC.md 8.4's grammar has the same two commas. Written as a block: `_ => { simplify by a, b },`.
