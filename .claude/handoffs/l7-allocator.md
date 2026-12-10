# L7 allocator: a page allocator in Strata (2026-12-10)

Goal (user, 2026-12-10): replace runtime.c's chunk allocator with a page allocator written in Strata (core), compiled to LLVM; shrink the block header to the count alone; no new C in runtime.c; libc only for `mmap`/`madvise`/`munmap` through `extern c`. Background: memory-rethink.md.

## Step 1 (this PR): audit and intrinsics

### What core offered before this PR

| Need | State | Where |
|---|---|---|
| load/store a word at address + word offset | yes, inlined LLVM (`load`/`store` through `inttoptr`+`getelementptr`) | `core.runtime.runtime_load/store` → `strata_load/store`; `backend/llvm/text.strata` `memory_access_lines` |
| load/store a byte | yes, inlined | `runtime_load_byte/store_byte` |
| copy bytes/words | C `memmove` call | `runtime_copy_bytes/words` |
| address arithmetic | yes: addresses are `s64` words; `+`, `&`, `%`, shifts are single instructions | — |
| pointer ↔ integer | yes: `word_of[T]`, `value_of[T]`, `owned_of[T]` (`?primitive`); `core.foreign.Ptr` is `distinct usize` | `core/runtime.strata` |
| atomics (load, store, exchange, cmpxchg, fetch-add) | **none** | — |
| `mmap`/`madvise`/`munmap` | **none** in core (runtime.c and tasks.c call them in C for stacks and the program image) | — |
| a "never allocates" check | **none** in next/. SPEC.md 11.1 mentions `noalloc` only as an extern's unchecked promise; nothing reads it | — |
| a C symbol defined by Strata code (so runtime.c/tasks.c can call a Strata allocator) | **none**: a Strata function's LLVM name is its own; runtime C calls `strata_allocate` | — |
| keeping core.runtime away from programs | yes: only core and std may `use core.runtime` (`elaborate/module.strata`) | — |

Externs of core take and give words only (`foreign_call` in `backend/lower/module.strata`: every parameter and the result `i64`, no crossing). A program's externs go through a crossing (`call_extern`, C types).

### Added

- `core.runtime`: `runtime_atomic_load`, `runtime_atomic_store`, `runtime_atomic_exchange`, `runtime_atomic_compare_exchange` (gives the word found; the write happened exactly when it equals `expected`), `runtime_atomic_add` (gives the word before). Each wraps an `extern c fn strata_atomic_…` that has **no C function**: the backend defines it in the program's own module as one `alwaysinline` LLVM function, `load atomic`/`store atomic`/`atomicrmw xchg`/`cmpxchg`/`atomicrmw add`, all `seq_cst` (same mechanism as `strata_load`).
- `core.runtime`: externs of libc's `mmap`, `munmap`, `madvise` (words; the `int` results are masked to their low 32 bits), and `runtime_map_pages(bytes)` (0 when the system has none), `runtime_unmap_pages`, `runtime_give_back_pages` (`MADV_FREE` = 5 on macOS), `SYSTEM_PAGE_BYTES` = 16384. Contracts: sizes positive, below `MEMORY_BOUND`, multiples of the system page; addresses non-zero and page-aligned.
- `elaborate/purity.strata`: `strata_atomic_…` stay inside the program (sealed, like `strata_load`).
- `backend/llvm/text.strata`: a program's own extern of one of these symbols, declared with `s64` parameters and result (`extern c "strata_atomic_add" fn …`), gets the module's definition instead of a C declaration (`words_only_definition`), so it links with no C function.
- Example `next/examples/run/atomic_words`: maps 64 KiB, loads/stores, exchange, both outcomes of compare-exchange, add, four tasks on separate carriers adding 100 000 each to one word (total exact), `madvise(MADV_FREE)`, `munmap`.

Decisions (also in the PR body):
- All atomics `seq_cst`. The allocator's atomics are off the fast path (cross-task frees, the global page pool); weaker orders can come later with a measurement.
- Atomics stay core-only (`core.runtime`). No user-facing atomic type: SPEC.md keeps counts non-atomic and tasks share nothing mutable.
- `mmap` and friends are declared in core directly (all words), not through std: the allocator lives in core, which can't depend on std.
- Platform layer (user, 2026-12-10): macOS is the current target only. OS calls (mmap/munmap/madvise now; threads and I/O later) stay in one small extern-c section (`SYSTEM_PAGE_BYTES` .. `runtime_give_back_pages` in `core.runtime`) that another platform swaps (Linux: direct syscalls, no libc). Nothing in the allocator calls `malloc`/`calloc`/`free`. If the section grows, split it into its own module restricted like `core.runtime` (the import rule in `elaborate/module.strata` names one module today).

## Step 2: the allocator in Strata

### Shape

New module `next/core/pages.strata` (core-only names, not `pub` beyond what lowering needs), written over words only (`s64`), with no records, lists or texts, so it never allocates:

- **Region.** One reservation per process of a large span (e.g. 64 GiB, `PROT_NONE`? No: `mmap` read/write, the system gives memory on first touch, as arenas do) carved into **pages of 64 KiB aligned on 64 KiB** (reserve span + 64 KiB, round up). A block's page is `address & -65536`. Reserving one span means the page of any heap block is found by masking with no lookup, and "is this a heap block" is `region_start <= address < region_end` (static blocks in the program image and `calloc`'d blocks fail it).
- **Page descriptor**: the first 64 bytes of each page (one cache line): size class (words), kind (normal / frozen / arena / large-run head / large-run tail), owning heap, live-block count, free-list head, bump pointer, next/previous page in the heap's list for that class, arena depth. A block's size, frozenness and arena depth come from its page: `page_of(block).class`.
- **Size classes**: words 1..8 exact, then ~4 per doubling up to 8 KiB (about 30 classes); a page holds one class. Above 8 KiB: a **large run** of whole pages (head descriptor holds the run's page count, tail pages point to the head).
- **Heap** (one per task, one per arena): per class the current page and a list of pages with free blocks; a pool of empty pages. Heaps live in a page of their own: no `malloc`/`calloc` anywhere in the allocator (user, 2026-12-10); its only system calls are the platform layer's.
- **Allocate**: class → current page → pop its free list, else bump; else next page with free blocks; else an empty page from the heap's pool, else from the global pool (lock-free stack, `runtime_atomic_compare_exchange` with a tag in the low bits for ABA), else grow the region's bump (`runtime_atomic_add`). Write the count word (1, or -1 in an arena), increment the page's live count.
- **Free**: `page_of(block)`; if the page's owner is the running task's heap, push on the page's free list, decrement live count; a page whose live count reaches 0 goes to the heap's empty pool; past a threshold (e.g. 16 empty pages) pages go to the global pool after `runtime_give_back_pages` (MADV_FREE). A free from another task (a block that came by a message and was not adopted) pushes on the page's **remote free list** with compare-exchange; the owner takes the remote list when its local list is empty (mimalloc's scheme).
- **Arena**: a heap whose pages have kind arena and its depth; the arena's end gives all its pages back at once. The 4 GiB-reserve-per-arena design (SPEC.md 10.3 decision) becomes pages of the region; `arena … size` is a page budget.
- **Frozen**: freeze copies into pages of kind frozen (count -1); `strata_frozen_end` gives the pages back.

### Hooking it in (no new C)

1. **Strata functions as C symbols.** runtime.c (`new_text`, `strata_copy_block`, …) and tasks.c (`strata_copy_start`, `adopt`, `heap_end`) allocate and free through `strata_allocate`/`strata_free`. Add to lowering a fixed table, like `memory_access_lines`, of core functions that are emitted under a C symbol with external linkage: `core.pages.allocate` → `strata_allocate`, `core.pages.free` → `strata_free`, `heap_start`/`heap_end`/`adopt_heap` → names tasks.c calls. Then delete the C bodies (runtime.c shrinks; nothing is added). Order: the Strata versions exist and pass the examples under a different symbol first, then the switch is one change.
2. **The running task's heap.** C keeps `now()->heap` (a `Heap *`, thread-local through the task). Replace `Heap` by a word: the address of the Strata heap's page, read with one extern `strata_current_heap()` that already exists in spirit (`now()->heap`). If adding that accessor is "a function added to runtime.c", ask main; the alternative is a thread-local global defined by the backend (`@strata.heap = thread_local global i64`) that tasks.c sets at each switch: also C, one line. **Question for main.**
3. **No poll inside the allocator.** Compiled functions poll `strata_attention` at entry and back edges (SPEC.md 9.7); a task switch inside `allocate` while it holds the global pool's lock would spin other tasks of that carrier. Needs a way to mark core functions as not polling (a lowering table, or a core-only attribute). **Question for main**: table vs attribute.
4. **Never allocating, checked.** A MIR pass over the allocator's functions (transitively, to a fixed point): no `CallNamed` of an allocating runtime symbol (`strata_allocate`, `strata_text_new`, copy routines), no count operations on blocks, every callee in the set; failure paths (a panic's message) excepted or made static texts. Declared as a lowering table for now (the functions of `core.pages`), an error at build if one allocates. A user-facing `noalloc` mark is a SPEC question (SPEC.md 11.1 names it for externs only); not needed for this goal.
5. **Purity.** Calls of `mmap`/`munmap`/`madvise` make a function impure; the allocator's are reached only through lowering's calls, which purity already ignores (SPEC.md 6.9 "core's own calls into core.runtime for memory don't count"). Add `mmap`/`munmap`/`madvise` to `stays_inside` only if `sealed_functions` needs it (fuzzing).

### tasks.c

- **Await hand-over (#1215 generalized).** Today `adopt` relinks a message's `calloc`'d blocks into the parent's `apart` list and rewrites each block's depth. With pages: a finished task's heap gives its non-empty pages to the awaiting task's heap (relink the per-class page lists, set each descriptor's owner): O(pages), no per-block work, no copy. The child's value is then valid in place. A Strata `adopt_heap(parent, child)` replaces the copy back for spreads (memory-rethink.md finding 4). The message path (`strata_copy_start` for channels, captures) keeps copying for now, but into pages of a message heap instead of `calloc` + links, and `adopt` of a message becomes `adopt_heap`.
- **Frozen copy.** `copy_frozen` writes into pages of kind frozen; `FROZEN` and `APART` bits disappear (the page says).
- **Shared** (`SHARED` count, scope table) is unchanged: it is a count value, not a header bit.
- `strata_move_leaf` (a block given away whole): with pages it can move only if its page moves; keep the copy for small blocks, move large runs by owner change.
- Survey (`survey_step`) reads size and depth: from the page.

### Order of PRs

2a. Lowering: core functions under C symbols; no-poll table; noalloc check over a table. Example: a core function exported and called from C (an existing runtime call path).
2b. `core.pages`: region, descriptors, classes, allocate/free/heap start/end, behind other symbol names; laws stated (a freed block is in its page's list; live count = allocated − freed; page_of(block) contains block). Example exercising it through a `core` test path.
2c. Switch `strata_allocate`/`strata_free` to the Strata ones; delete the chunk allocator, `block_apart`, free lists from runtime.c; `STRATA_MEMORY`/`STRATA_LEAKS`/`STRATA_POISON` reports read the page descriptors. Full bootstrap; measure compiler build RSS and time against main (memory-rethink.md: 2.29 GB peak, 685–800 MB live).
2d. tasks.c: heap adoption at await, message copies into pages, frozen pages.

## Step 3: the header (count word only)

After 2c the word at `block[-2]` is written by nobody that needs it. Readers to change (all found by grep `[-2]` / `offset: -2`):
- runtime.c: `strata_allocate` (writes), `block_apart`, `strata_free` (size, APART, depth), `strata_copy_block` (size).
- tasks.c: `survey_step` (depth, size), `strata_copy_start` (depth, FROZEN, size; writes the copy's header), `strata_move_leaf` (APART, size, depth), `adopt` (rewrites depth).
- core/runtime.strata `owned_here` (arena depth for count -1) → a call reading the page's depth.
- Lowering: no read of `block[-2]` today (`count_lines` reads only `[-1]`; the copy and release routines go through `strata_copy_start`/`strata_free`). Static constants (`text_constant`, `integer_constant` in `backend/llvm/text.strata`) already carry only the count before the block (address = global + 8).
- Then allocate `size + 1` words instead of `+ 2`; classes count the count word.
Static blocks are outside the region, so `page_of` is only called after the region test (or on blocks whose count is ≥ 1, which are heap blocks).

## Open questions for main

1. How runtime C reaches the running task's Strata heap (accessor vs backend thread-local) — both touch C slightly.
2. No-poll marking: lowering table vs attribute.
3. Region size and page size (64 KiB pages, one reserved span) — fine to decide in 2b with measurements.

## Step 2 progress (2026-12-10)

Decision (user, 2026-12-10): **no-poll is a lowering table** (`never_polls` in `backend/lower/module.strata`: every routine named `core:pages.…` loses its `strata.poll` calls, entry and back edges); a keyword if a second module needs it. Why it is needed, independent of locks: `strata_attend` stops a cancelled task (`task_stop`), so a poll inside allocate/free would unwind with heap lists half-linked, and the C runtime calls the allocator where the task must not yield (task end's `heap_end`, copies under way). Each call of the allocator does bounded work except `heap_end`/`heap_adopt` (O(pages)).

2a (PR #1228): `next/core/pages.strata`. 64 GiB region reserved once (address space only), 64 KiB pages aligned on 64 KiB; 45 size classes (3..16 words exact, then 4 per doubling up to 2048 words with the header); runs of pages above that; runs over 16 pages mapped on their own. Descriptor = the first 16 words of a page; heap = a page of its own (tallies at fixed offsets the C runtime reads: 3 live blocks, 4 live words, 5 allocated, 6 peak, 7 page words). Shared pools per run length: lock-free stacks, 16-bit tag in the low bits; `MADV_FREE` once pools hold more than 256 pages; heaps keep up to 16 empty pages. Remote frees (another task's block) go on the page's remote list (CAS), taken in by the owner when the page is otherwise full. `core.pages` kept out of programs and the prelude like `core.runtime`.

2b (stacked PR): wired in.
- `core.pages` routines named `strata_…` get their C names (`exported_symbol` in `backend/llvm/text.strata`): `strata_allocate`, `strata_allocate_in`, `strata_free`, `strata_pages_start`, `strata_heap_start`, `strata_heap_end`, `strata_heap_adopt`, `strata_heap_limit`. Lowering always requests them (`allocator_requested`); the extern declarations of those symbols are left out, and each LLVM part that doesn't define one declares it.
- `@strata_heap` is a thread-local defined with the program's entry; `strata_heap_now` (core.pages extern) is an inline load of it. tasks.c sets it wherever `n->heap` changes (task switch, arenas, await into the scope's heap).
- runtime.c: the chunk allocator, `block_apart`, `heap_of`, free lists, `tally` and the leak table are gone; `Heap` holds `pages` (the Strata heap word); `heap_end` reads the tallies by offset. tasks.c: a message's copies go into a heap of their own (`Message.pages`), adopted whole (`strata_heap_adopt`) by the receiver, ended if dropped; a task's heap handed with its value is `heap_adopt` (O(pages)); `strata_move_leaf` always copies now (a block keeps its page).
- Check (`allocating_allocator` in `backend/module.strata`): every routine of `core.pages` and every routine they call, transitively, has no count operation, no call through an address and calls no foreign function but words, atomics, mmap/munmap/madvise, `strata_heap_now` and `strata_panic`. A build fails otherwise.
- Bootstrap from a seed older than this: `NEXT_SEED_RUNTIME=<runtime.c of main before 2b>` links stage 1 with the old runtime (the seed's backend gives no C names).
- Lost for now: `STRATA_LEAKS` (lists nothing) and `STRATA_ALLOCATIONS` (no sites noted); STRATA_POISON is kept (core.pages poisons, flag from `strata_pages_start`). Remote frees of a run block are pushed on its head page's remote list and never taken in (no case known that frees another task's run).

### Measured (2026-12-10): 2b against main
Both binaries built the same way (bootstrap, no `--release`). Each one built the same input 3 times, one after another: `build compiler-next` of main at df79cc93 with main's runtime, a cold build (there is no build cache but the runtime object). `/usr/bin/time -l`, medians.

| | peak RSS | instructions | user | real |
|---|---|---|---|---|
| main (chunk allocator, C) | 3.23 GB | 505.5 G | 52.9 s | 15.4 s |
| 2b (core.pages) | 3.10 GB | 1362.9 G | 130.2 s | 26.5 s |

RSS is about the same (-4%). CPU is 2.6x worse: as built, the Strata allocator costs far more instructions per allocation than the C one. Causes not yet measured. Suspects, to profile first (`sample`/Instruments on a build):
- Every `get`/`put` is a call of a core.pages routine, then of `runtime_load`/`runtime_store`, with contract checks on `address != 0`/`offset >= 0`. Not inlined: the routines have external linkage, and the build is not `--release`.
- `zero_words` zeroes word by word, at every slot taken from a free list or a non-fresh page. C did `memset` only on free-list reuse.
- `class_of` loops; `allocate_in` updates 4 tallies plus peak through calls; `strata_heap_now` is a TLV call on macOS.
- `strata_allocate` → `allocate_in` → `small_slot` → …: about 6 calls deep before a slot.
Next steps: profile; mark the hot path for inlining (or lower `get`/`put` to `strata_load`/`strata_store` directly, which are inline); a class table instead of the loop; zero with `strata_copy_…`/memset or rely on fresh pages; measure again with `--release` too. Don't measure the other agent's malloc baseline against this until the CPU gap is understood.

### State and next steps (handoff)
- PRs: #1228 (2a, base main), #1230 (2b, stacked on #1228). Neither is merged. Coordinator: an optimizer runtime.c PR on task-heap hand-over lands first. #1230 then rebases, and core.pages keeps its rule: free blocks and empty pages go back to the global pool at hand-over, not to the awaiter (in `heap_adopt`: move only pages with live blocks, and pool the giver's empty pages and free lists).
- Worktree `/Users/neosapien/dev/strata-pages` (branch next-l7-pages-wire); main reference built at `/Users/neosapien/dev/strata-mainref` (df79cc93); raw timings in the session scratchpad only.
- Then 2c/2d from the plan (frozen pages, message copies without per-block work), and step 3 (count word only).
