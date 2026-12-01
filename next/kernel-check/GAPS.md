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

## Round 5

### 7. What the kernel's time goes to

The yardstick (every law of `compiler-next`) takes about 34 s. Measured with `sample`:

- 10.7 s is reading: lexing, parsing and elaborating core and the compiler, before any law.
- `walk.map_expression_identity` alone is 12 s and `map_identity` 11 s more. Both are one `simplify` per constructor of the tree's group. The time is in `kernel_core`'s structural `==` on terms, `instantiate` and `lift`, and in copying lists: `simplify` unfolds every definition before it rewrites, so each statement holds the whole body of every function it names, and each field access or match on a type of the tree's group is a recursor with 21 motives and about 150 cases. Every rewrite copies and compares those terms.
- Done here: a law's left side is tried only where its head stands (40.5 s to 34.9 s).
- Not done: unfolding a definition only when its recursor then meets a constructor. It needs the recursor an unfolded recursive function leaves behind folded back into the function's name, or a law's left side no longer matches. With it a term stays the size of what is written.

### 8. A hypothesis is never rewritten, and a law with a condition is no rewrite

`simplify` rewrites the goal. A hypothesis `all(xs + ys, test)` is not split by a law about `all` and `+`, and a law `requires p holds a == b` is not used as a rewrite even when `p` is a hypothesis. `walk.map_children_maps` needs both (below).

### 9. `Bool` values and propositions

A condition in code is a `Bool` value (`Integer.at_most_value(a, b)`, a type's `same`); a law's `requires` and `holds` are propositions. `if c { … } else { … }` in a proof gives `a <= b` as a fact when `c` is a comparison of integers, and `simplify` decides a comparison by linear arithmetic where the hypotheses give it. A `requires` that is a `Bool` function's result (`all(children(node), …)`) gives no proposition about each item: nothing takes `Bool.and(p, q) == true` apart inside a proof.

### 10. A proof can't name a loop

A `for` in a function's body is a fold in the kernel, but a law can only speak of whole functions: a fact about a loop needs the loop moved into a function of its own (as round 4 did in `walk.st`), or the loop's `invariant` clauses read as the fold's induction, which is not built.

### 11. After `map_children_maps` (same round)

Items 8 and 9 are built: `simplify` and `arithmetic` take `Bool.and(p, q) == true` and a decided order apart into facts, a law with a `requires` rewrites when the goal's hypotheses hold its conditions, and a proof may `match` on a value that is no variable. Item 10 was met by moving the 12 loops of `children` into functions of their own. The whole yardstick now takes 191 s, of which `walk`'s laws are nearly all: item 7's fix (unfold a definition only when it then computes) is what the time needs.

## Round 6

### 12. Speed: done and left

Item 7 is built (`kernel_rewrite.normalize`): a definition is unfolded only where it computes; the recursor a recursive function leaves behind is matched against the values of the definitions in sight and written as the call again; `simplify` opens a call only when no law applies and a law's left side or a comparison waits inside it. A field of a non-generic record is a definition of its own. The 179 laws: 191 s to 29 s, of which 8.6 s is reading core, std and the compiler. The 10 sugar pairs take 0.44 s together; a list lemma of `walk` about 0.1 to 0.5 s; the splits over every expression form (`map_expression_identity`, `expression_children_kept`) 2 to 5 s each: one `simplify` with 20 laws for each of 61 forms.

Left: a match written inside a function's body is still a recursor of the whole group once the function is opened (only whole functions and fields fold back); `kernel_core`'s structural `==` reads what two applications share before it finds where they differ.
