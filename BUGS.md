# Bugs to fix

Bugs in the current compiler, core, std and runtime; remove an entry in the PR that fixes it. Each was reproduced on main at 1d2b1963 (2026-12-12). The lab's bugs left with the lab (tag `last-lab`).

## Verification

- [ ] **`verify` panics writing the proof cache after a law proven by the kernel.** A package with `mirror` over a `Tree[T]` and `law mirror_twice[T](_tree: Tree[T]) holds mirror(mirror(_tree)) == _tree by { match _tree { Leaf => compute, Node { left, value, right } => { mirror_twice(left); mirror_twice(right); simplify } } }` prints `law: proven [kernel]`, then panics: "a value is outside its refined type: an argument of `verification.proof_cache.write_hash#16`" (in `encode`, `write_cache`, `command.verify.verify_packages`). Without the law, or with the law and no `by`, it ends normally.
  Where: compiler verification.proof_cache (the hash written for a kernel verdict). Source: v06-docs. Confidence: sure (reproduced).

## Backend

- [ ] **an array of arrays of a fixed length leaks.** `row: [4]s64 = filled_array(element: 1); g: [3][4]s64 = filled_array(element: row); console.print(f"{g[0][1]}")` ends with 2 blocks live (`STRATA_MEMORY=1`), with the shared seed and origin/main's core as with this branch.
  Where: compiler backend, counts of a `[n]T` whose elements are `[m]U` (an inline array inside a boxed one). Source: next-fixed-array-filled PR. Confidence: sure.
- [ ] **indexing a `[n]Bool` held in place gives LLVM text that does not compile.** `flags: [2]Bool = filled_array(element: true); console.print(f"{flags[0]}")` lowers `core:collections.at#…<core:numbers#1,core:types#9,2>` as taking an `i64` while passing the `[2 x i64]` aggregate (opt: "'%v' defined with type 'i64' but expected '[2 x i64]'"). `[2]s64`, `[2]f64`, `[3]u8` work (`inline_arrays`, `filled_arrays`).
  Where: compiler backend lowering of `Index` on an inline `[n]T` whose element is `Bool`. Source: next-fixed-array-filled PR. Confidence: sure (reproduced on main's build).
- [ ] **a list of bare `s128` and a lambda that captures an `s128` lower with `i64`.** `mut xs: []s128 = []; mut xs.push(v)` gives `call i64 @"core:collections.push…<class p>"(…, i64 %v)` with `%v` an `i128` (opt: "defined with type 'i128' but expected 'i64'"); `[Slot { coefficient: slot.coefficient * times } for slot in form.slots]` with `times: s128` loads the capture as `i64` and multiplies it as `i128`. A record holding the `s128` works in a list (rung 1 keeps its bounds as `Limit { most: s128 }` and scales forms with a loop until this is fixed).
  Where: compiler backend lowering of generic list routines (element class) and of lambda captures for `Signed[128]`. Source: next-rung-fast PR. Confidence: sure (reproduced in the build of the compiler).

## Printer

- [ ] **The printer drops the type of a static call on `usize`.** `strata fmt` on a package with `fn main(cap console: Console) { console.print(f"{usize.maximum()}") }` refuses to write it: the printed text gives "no `maximum` is in scope" (`examples/run/word_sizes` shows it). `usize.exact(x)` likewise becomes "no `exact` is in scope, and `Int` has no method `exact`".
  Where: compiler print (static calls on a machine integer type). Source: no-wrap-usize PR. Confidence: confirmed.
- [ ] **The printer drops the type of `usize.checked(...)`.** `fn f(x: Int) -> usize { match usize.checked(x) { Some(i) => i, None => 0 } }` reprints to text that gives "no `checked` is in scope, and `Int` has no method `checked`", then "`Some` is not a member of `Never`", so `strata fmt` refuses it. The compiler writes `usize(x)` (a Result) instead.
  Where: compiler print (static calls on a machine integer type). Source: no-wrap-usize PR. Confidence: confirmed.
- [ ] **The printer writes a distinct type's literal with an unresolvable path.** Reprinting `compiler/backend/mir/count.strata`, where `BlockIndex` was not imported, wrote `backend.mir.BlockIndex(1)`, which the checker can't resolve. The file's own import fixed it there. The printer should write a name the module can resolve, adding the import or writing the path through an existing one.
  Where: compiler print (expressions, sugar). Source: compiler-reorg PR #979. Confidence: confirmed.
