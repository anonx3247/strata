# Native backend: measurements and the convention probe (milestone 0)

## Calling convention (LLVM 2026-12, `arm64-apple-macosx`, default `ccc`), read from clang -O1 output of probe signatures

| shape | where LLVM puts it |
|---|---|
| words | x0–x7, then the stack, 8 bytes each, from [sp] at the call |
| i128 parameter | two consecutive registers, **not** aligned to an even register (`(i64, i128)` → x0; x1, x2) |
| i128 that does not fit in the registers left | on the stack, 16-byte aligned; the registers left are skipped (x7 stays unused) |
| `[N x i64]` parameter | N consecutive registers when all fit; otherwise all on the stack, and every later word goes on the stack too |
| `[12 x i64]` parameter | on the stack, in place (not by reference) |
| `[N x i64]` result, N ≤ 8 | x0 … x(N-1) |
| `[9 x i64]` result | through memory at the address in x8 (sret demotion) |
| `i1` result | `and w0, w0, #1` by the callee |

Probe: `scratchpad/native/probe/probe.ll`. Vectors not probed yet (deferred with SIMD).

## MIR size and per-part LLVM time

Not measured yet: needs a cold self-compile (asked for first).

## Milestone 1 (2026-12-16)

- `STRATA_BACKEND=native strata build examples/run/hello` links and prints `hello, world`. Six routines went to the LLVM fallback part (`STRATA_NATIVE_LEFT`): four core atomics, `core:numbers.int_word` and one instance of `core:collections.get` (wide integers).
- Of the first 12 `examples/run`, 11 match `expected.txt` and `arena_reuse` matches too, but takes 44 s. Every register is spilled to its own cell and nothing is inlined, so the code is slow. The linear scan comes in milestone 2.
- Compiler bug found on the way: a list comprehension over a range whose end is a `u32` (`[x for x in 0..n]`, `n: u32`) gives an empty list. A `for` loop over the same range runs 5 times, and a `u64` end works. The native code uses `0..usize(n)` to avoid it.
