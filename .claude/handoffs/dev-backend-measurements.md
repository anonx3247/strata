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
