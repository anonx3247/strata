# Strata

Contract programming for mortals.

Strata is a strongly and statically typed, compiled, opinionated programming language. Express the high-level invariants, relationships and rules your program follows, and prove your program respects them.

```strata
type Tree[T] =
  | Leaf
  | Node { left: Tree[T], value: T, right: Tree[T] }

/// Mirroring twice gives the tree back.
law mirror_twice[T](tree: Tree[T])
  holds mirror(mirror(tree)) == tree

fn divide(_n: s64, divisor: s64 where it != 0) -> (quotient: s64, remainder: s64)
  ensures quotient * divisor + remainder == _n {
  (_n / divisor, _n % divisor)
}
```

- **Contracts and laws**: state what must hold, and the compiler proves it, statically, with an SMT solver, or with a written proof.
- **Preconditions and postconditions**: refinements in types and `requires`/`ensures` on functions, instead of flaky unit tests.
- **Explicit effects**: anything that touches the outside of the program is a capability, passed as an argument, so you always know what a function can touch.
- **Structured concurrency**: safe, explicit, uncoloured concurrency with scopes, tasks and channels.
- **Manual memory when you need it**: reference counted by default, with owned values, arenas and shared references when you need the performance.

## Why

Proofs are better than tests, and automatic proofs are even better. Agentic programming is here to stay, and a force multiplier only so far as we trust what it does: code must stay legible, and we must rely on proofs of high-level laws rather than thousands of AI-generated unit tests.

The philosophy of Strata is to write clear, procedural code, to be explicit about your assumptions and guarantees everywhere, and to use types, laws and contracts to ensure your code is correct. The full manifesto is in the [introduction](https://strata-lang.dev/docs/).

## Install

On macOS (Apple silicon):

```sh
curl -fsSL https://strata-lang.dev/install.sh | sh
```

This installs the compiler and toolchain to `~/.strata`; you may need to add `~/.strata/bin` to your `$PATH`.

> This installs the pre-alpha prototype compiler. I am building a full rewrite (in `next/`), which is not on par yet; the docs describe the new version of the language.

## Hello, world

Run `strata init` in a git repository, then edit `main.strata`:

```strata
use std.io.Console

fn main(cap console: Console) {
  console.print("hello, world")
}
```

```sh
$ strata run
hello, world
```

## Learn more

- [The docs](https://strata-lang.dev/docs/): the language, page by page.
- [SPEC.md](SPEC.md): the language the rewrite implements.
- [CLAUDE.md](CLAUDE.md): how to build Strata from source and work on it.
