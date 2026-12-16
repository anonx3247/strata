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

## MIR size and LLVM time (cold self-compile, fresh HOME, two runs, 2026-12-16, at 076f17878 + milestone 1)

- Whole build: 21.5 s and 18.1 s wall, 59.4 s and 56.1 s user (11 carriers).
- MIR handed to LLVM: 131 parts, 18,135 routines, 203,446 blocks, **1,936,009 instructions** (1,744,739 in -O0 parts, 174,800 in -O1 hot parts, 16,470 in the -O2 allocator part).
- The LLVM phase (first part started to last part's object written): **4.2 s and 3.7 s wall**.
- Per-part CPU time could not be read: a part's task takes from its start file to its end file, but tasks wait on carriers in between, so the per-part spans add up to 190–210 s and say nothing about CPU. Getting CPU per part needs a clock passed down to `part_object`.
- Budget per MIR instruction for the target (0.8 s CPU): about 410 ns, roughly 1,500 cycles.

## Milestone 1 (2026-12-16)

- `STRATA_BACKEND=native strata build examples/run/hello` links and prints `hello, world`. Six routines went to the LLVM fallback part (`STRATA_NATIVE_LEFT`): four core atomics, `core:numbers.int_word` and one instance of `core:collections.get` (wide integers).
- Of the first 12 `examples/run`, 11 match `expected.txt` and `arena_reuse` matches too, but takes 44 s. Every register is spilled to its own cell and nothing is inlined, so the code is slow. The linear scan comes in milestone 2.
- Compiler bug found on the way: a list comprehension over a range whose end is a `u32` (`[x for x in 0..n]`, `n: u32`) gives an empty list. A `for` loop over the same range runs 5 times, and a `u64` end works. The native code uses `0..usize(n)` to avoid it.

## Milestone 2: linear scan, every examples/run program against LLVM (2026-12-16)

- 159 programs, each built with `STRATA_BACKEND=native` and with LLVM, run, and compared with expected.txt and exit-code.txt.
- 155 match on both backends. capabilities and world differ from expected.txt on both (they read the environment), so they say nothing about the backend.
- 2 differ on native alone: checks_at_call and extern_requires. A panic from a failed `requires` lists one more frame, the callee's (`in checks_at_call:main.picked`), which the LLVM build has no frame for. Not fixed yet.
- The entry routine is under the local symbol `strata.entry`, so traces leave it out as they leave out `main`. This fixed 8 programs whose traces listed `strata$entry`.
- Left for LLVM in every program: core:runtime's atomics and core:numbers.int_word. Collection gets with wide values are left in some programs.
- Run time: arena_reuse takes 2.4 s native and 0.7 s LLVM (it took 44 s with every register spilled). Most programs run in 0.4 s either way.
- The extra frame: in those two programs, the dev LLVM pipeline (`inline` with threshold 25) inlines the routine whose `requires` fails (`picked`, `labs`), so its frame is gone from the trace. A native inliner of small routines (sized by operations, copies and constants left out) made both match, but then extern_ensures and where_part_writes lost a frame (`getpid`, `grow`) that LLVM keeps. These four expected.txt files pin LLVM's inlining choices. Matching them all needs LLVM's inline cost model, so the inliner is not in this PR.

## Milestone 3: the native backend builds the compiler (2026-12-16, at fbe09a208)

- Stage A: the LLVM-built compiler builds `compiler` with `STRATA_BACKEND=native`. 5,567 of the 18,135 routines are left for LLVM (the most: core:collections 1,454, strata:verification 1,006, strata:backend 937, strata:elaborate 506). Stage A builds and runs hello world.
- Stage A builds itself natively (stage B), and stage B builds stage C: A, B and C are the same bytes. The native-built compiler gives the same executable as the LLVM-built one.
- A native-built compiler is slower: building `compiler` takes 44–51 s wall (146–179 s user) against 10–11 s (29–30 s user) for the LLVM-built one, since its own code is unoptimized and spills more.
- The backend phase, timed with marker files (three runs of an LLVM-built compiler, warm front-end cache):

| step | wall |
|---|---|
| native parts (131, in parallel) | 0.46–0.49 s |
| the fallback object (5,567 routines, one LLVM module, -O0, one thread) | 4.23–4.39 s |
| link | 0.09–0.11 s |
| total | 4.79–4.96 s |

- LLVM's phase was 3.7–4.2 s wall (milestone 0). The native parts are already below the 0.8 s target. The serial fallback is what makes the total slower than LLVM, so the next step is to select more routines (wide values, aggregates, cleanups) so that the fallback shrinks. Building the fallback in parts would be the stopgap.

## Milestone 4: nothing of the compiler left for LLVM (2026-12-16)

- Native now selects landing pads (LSDA in `__gcc_except_tab`, `__gcc_personality_v0`), wide integers and aggregates (several registers, arm64's convention), wide comparisons and arithmetic, and atomics (`ldar`, `stlr`, `swpal`, `ldaddal`, `casal`). The compiler leaves nothing for LLVM (5,568 routines before); the examples leave a few vector, bfloat16 and over-8-word routines.
- Fixed point: the LLVM-built compiler builds A natively, A builds B, B builds C: A, B and C are the same bytes.
- examples/run, native against LLVM: 157 of 160 match; checks_at_call and extern_requires differ by one trace frame (accepted); world differs from expected.txt on both.
- Backend phase on a quiet-ish machine (load 6–9): native 1.1–1.4 s, fallback 0.01–0.03 s, link 0.1 s. Under load (18–34) it is 1.5–2.8 s. Gate (1 s) not met yet; next is a flat-array representation of registers and instructions.
