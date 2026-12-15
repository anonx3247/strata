# Verification

`strata verify FOLDER [SELECTOR]` proves a package's obligations, or those of the definitions the selector names. It prints a line for each obligation with its verdict and the rung that decided it, then the count per verdict. SPEC.md section 8 is the full statement.

```
main.mirror node 21, termination: proven [static] (static pass)
main.mirror node 24, termination: proven [static] (static pass)
main.mirror_twice node 10, law: proven [kernel] (not asked)
```

## Obligations

One for each:

- written condition: a callee's `requires` at each call, a function's `ensures` at each return, a refinement wherever a value takes the refined type, an `assert`, a loop `invariant` (on entry and after each pass), a law, and each contract law at each impl;
- implicit condition: a machine integer or float operation stays in range, a divisor isn't zero, an index is in range, a `panic` is unreachable, an extern's `requires` holds;
- termination of a function a proof sees through.

A proven `ensures` means it holds and the function ends. A function whose end isn't proven gets "proven if it ends".

## The rungs

Each obligation climbs until a rung decides it:

| rung | what | cost |
|---|---|---|
| static | one pass over the typed tree: integer ranges, nonzero values, difference bounds, lengths, the members a value may be | no search |
| z3 | the SMT solver, on hash-consed terms | at most 2M resource units per query |
| kernel | a written proof (`by { … }`), checked step by step | the proof's length |
| fuzzing | generated inputs meeting the `requires`, for what no rung decided | 100 cases, 10 s each by default |

A law or `assert` with a written proof goes to the kernel alone; a failed step is reported with its goal. A fuzzed check is never counted as proven; one that fails in a run is refuted, with the input.

Options: `--rung static|z3|kernel` stops at a rung, `--require proven` fails on any other verdict, `--no-fuzz`, `--runs N`, `--seed N`, `--case-seconds N`, `--times` (each obligation's time), `--scripts` (the SMT scripts), `--assumed` (the trusted `assumed` contracts of capability code), `--z3 PATH`.

## Written proofs

The steps: `simplify` (by named laws), a law called as a fact, `unfold f`, `witness e`, `assume p` (capability code only), `lemma h: p by …`, `calc`, `compute`, `arithmetic`, `nonlinear`, `bits` (the last two through Z3) and `auto`; `match` and `if` split a proof by cases.

```strata
type Tree[T] =
  | Leaf
  | Node { left: Tree[T], value: T, right: Tree[T] }

fn mirror[T](_tree: Tree[T]) -> Tree[T] {
  match _tree {
    Leaf => Leaf,
    Node { left, value, right } => Node { left: mirror(right), value, right: mirror(left) },
  }
}

law mirror_twice[T](_tree: Tree[T])
  holds mirror(mirror(_tree)) == _tree
  by {
    match _tree {
      Leaf => compute,
      Node { left, value, right } => {
        mirror_twice(left)
        mirror_twice(right)
        simplify
      },
    }
  }
```

## What a proof buys

Verdicts are kept in the package's `strata.proofs`, each found for a definition's code hash and stamp under one prover (the hash of its definitions' code hashes); the file is committed. A definition that didn't change isn't proven again. `strata build` leaves out every run-time check proven there; `--no-verify` keeps them all. `build --release` runs `verify` first.

`build --release --certify` writes `EXE.certificate`: the proofs, tied to the executable's hash. `strata check-certificate FOLDER NAME.certificate` builds the package again, compares, and replays each proof.

What is trusted: the kernel, Z3 for the `nonlinear` and `bits` steps and rung 2, the C runtime, LLVM, and the `assumed` contracts of capabilities.
