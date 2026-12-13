# Allocators: a guide for agents optimising their area

User docs: `docs/allocators.md`. Rules: SPEC.md 10.1 (sticky growth), 10.3 (arenas, destinations, allocator blocks), 10.5 (task ends), 10.8 (`Mutex` heaps). Code: `core/allocator.strata`, `compiler/backend/mir/mutexes.strata`, `core/pages.strata`, `compiler/backend/mir/destinations.strata`, `compiler/backend/mir/under.strata`.

## What to reach for

- **Many short-lived values, one result** (a request, a file, one definition compiled): `arena (inputs) { … }`. It saves the count operations and the frees one by one. The result is built in the outer heap (destinations), so it is not copied out.
- **One long-lived structure among churn** (an index, a tree): `mut p := pool()`, build it in `p { … }`, `mut p.close()` once nothing holds it. It saves scattered memory, not counting: a pool's blocks are counted as a task's are.
- **Memory from somewhere else** (a fixed buffer): implement `Allocator` with `counting` `Uncounted`; see `examples/run/bump_block`.

Measure before and after with instructions (`/usr/bin/time -l`, median of several small runs), not wall time on a loaded machine.

## Measured numbers (instructions, dev builds)

- Arena that returns a number: about 2,200 instructions each. A 2-item list: 5.0k (7.5k before destinations).
- Tree built in an arena: 4.88 G with destinations, 5.94 G when copied out; 124 MB copied before, 0 now.
- Compiler stage arenas (lex+parse, lowering): with destinations they cost nothing and gain nothing over no arenas. They are not on main.
- `pool_world pool` (300,000 tree inserts among churn): 10.94 G with each allocation calling `Pool.allocate`, 10.68 G with the earlier heap switch (+2.4%). Lookups the same.
- `bump_cost` (text and list built 20,000 times), `--release`: 1.49 G on the task heap, 1.42 G under a bump allocator (-4%). Dev build: 1.79 G and 2.06 G, since the allocator's `allocate` is in another part and not inlined. Measure allocators in release builds.
- `pool_world` under a pool, `--release`: 0.7% less than on the task heap.
- Frees on the task heap pay no mark check: only the copies specialised to an allocator check the mark.
- `mutex_heaps`, many `Mutex`es from a loop: 1164 M → 216 M instructions, 787 MB → 8.2 MB with one heap per site per thread. Few `Mutex`es: unchanged.
- Sticky growth (2000 × 2000 push, append, insert): +0.11%.
- Task heaps handed over unless pages hold over 8× live words: cold `build compiler` copies at task ends 1.51 GB → 0.46 GB, same instructions, no RSS cost. Handing over always: 0 copied but +0.9 GB peak RSS.

## Pitfalls

- **Arenas don't make allocation cheaper.** An arena's blocks come from the same size classes and code as a task's. If your profile is in `allocate_in`, an arena won't help; fewer allocations will.
- **Arenas don't free memory until they end.** Not for a long-lived loop.
- **A block body can't spawn**, await, select, race, open an arena or another allocator's block, or jump out (`return`, `?`, `!`, `break`, `continue`). Put the parallel part outside and the allocator block inside each task.
- **A task can't capture an allocator.** Make the pool inside the task that uses it.
- **An allocator block can't open inside an arena.**
- **No-heap allocators count their blocks.** Blocks are marked with header bit 28 and freed through `A.free` in the `name|given:A` copies, which take the allocator as a hidden last parameter. The body's value may hold blocks: the instructions building it allocate on the task's heap. Code outside the copies does not check the mark.
- **Closing is a duty.** Each path out must `close` the allocator or return it; `close` requires `live() == 0`, so drop every value made in it first.
- **Destinations follow only what reaches the value.** A block the pass can't trace is copied out at the end; `strata run --copies` shows it.
- **A `Mutex` at an unbounded site shares a heap.** Its site's heap is per thread and lockless; `place_mutexes` (`compiler/backend/mir/mutexes.strata`) picks it. Making `Mutex`es in a loop is cheap now; don't pool them by hand.
