# Coordinator handoff: next discussion, optimisations the compiler suggests (2026-12-06)

## State
- Merged today: #957 (SPEC: globals, state capabilities, capabilities implicit inside a module, `Shared` renamed `Ref`, `Atomic`/`Mutex` §10.8) and #972 (REBUILD: every other language decision of 2026-12-06, with the SPEC sections each changes; SPEC.md not yet rewritten for them).
- Open questions recorded in #972: defers on panic (coordinator recommends yes), a growing arena's address reservation (4 GiB proposed).
- To do: write #972's decisions into SPEC.md section by section; check next's type checker reads a sum bound `T: A | B` as "one member".
- Rebuilder has the compiler-next review handoff (next/notes/handoff-2026-12-06.md) and the `order_of` → `Ordering` note.

## Speed data (rebuilder, 2026-12-06)
- No per-rung timings exist (static vs kernel vs Z3).
- compiler-next building itself: ~56 s wall (seed stage); 2026-12-04: 236.9 G instructions, 15.3 s.
- check of core + std: about a minute; uncached check 63 M allocations vs 9.8 M cached (#954 fixed the cache).
- Kernel yardstick: 39 laws, 79 s user (#952).
- Goal (user): cold build without Z3 under 1 s at least, 100 ms target, 10 ms ideal: today two orders of magnitude off. Cheap first measurements: `time next check next/compiler-next` cold vs warm; `verify` of one module per rung.

## Next topic: the compiler suggests optimisations instead of applying them (user)
User's position (from the review notes):
- Loop-invariant motion: tell the programmer "this doesn't change across the loop, move it out" instead of moving it silently; also clearer code. `invariant` clauses could help LLVM.
- Constant propagation / dead branches: report dead code and branches that always go one way.
- Control-flow specialisation: give the information to the programmer.
- Vectorisation: SIMD should be visible in code, never automatic.
- Compile speed: not doing these passes on every build makes builds much faster; an on-demand optimisation/profiling mode reports suggestions.
- Non-`mut` variables could be marked constant in the IR for LLVM.
Related: #936 (L7, fast lexer, open), #933 (allocation and O-notation proofs, IDEAS, open), the backend tour findings (proven checks still compute their condition; every value a heap block; no Dup/Drop cancelling).
Questions to settle: which LLVM passes stay on by default (register allocation, instruction selection, inlining?), what a suggestion looks like (a `fix`-able rewrite on the tree, a warning, a report from `strata optimise`), whether suggestions need proofs (an invariant hoist is only valid when the expression is pure and the loop runs at least once), how SIMD is written (a `Vector[f32, 8]` type, `ROA` columns), and what -O levels mean then.
