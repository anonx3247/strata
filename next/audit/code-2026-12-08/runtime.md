# Audit: next/runtime (runtime.c, tasks.c)

Read-only audit of /Users/neosapien/dev/strata-audit/next/runtime at origin/main. Nothing was built or run, so every scenario comes from reading the code. CONFIRMED means the code path is plain from the source. PLAUSIBLE means it depends on how the code is used, or on something I did not check.

## HIGH

### H1. An arena that ends with live blocks leaves its depth reusable, so later frees corrupt the next arena's tallies and can lead to use-after-free (PLAUSIBLE)
- tasks.c:2550-2564 (`strata_arena_end`), runtime.c:649-654 (`heap_of`), runtime.c:657-699 (`strata_free`)
- Defect: when `arena->live_blocks > 0`, `strata_arena_end` returns without freeing the arena, but the depth stays free. A block finds its heap only by the depth in its header (`heap_of`). So after a new arena opens at the same depth, freeing a leftover block X from the old arena is charged to the new arena: its `live_blocks`/`live_words` go down, and X (a small block) goes onto the new arena's free list.
- Scenario: arena A1 (depth 1) ends while an `End` (or any block still held from outside) X is live. Arena A2 opens at depth 1 and allocates Y. X is now dropped. A2.live_blocks goes 1 -> 0 while Y is still live. A2 ends, sees live_blocks == 0, and `heap_end` frees A2's chunks while Y is still reachable: use-after-free. The same miscount feeds `frees_untallied` and the STRATA_MEMORY report.
- Fix: give each arena a unique id in the header instead of (or as well as) the depth. Or keep a kept-alive arena on a "retired" list and stop new arenas reusing its depth while it has live blocks. Or have `strata_free` check that the block's chunk belongs to the heap it resolved.

### H2. A channel capacity the program chooses goes straight to an unchecked `calloc` (CONFIRMED)
- tasks.c:1617-1626 (`strata_channel_new`), 1557-1560 (`buffer_push`)
- Defect: `calloc((size_t)capacity, sizeof(Message))` is not checked. With a huge capacity (for example 10^12) it returns NULL, and the first `buffer_push` writes through a NULL-based pointer at a large offset. That is a wild write, not a clean fault. A negative capacity also gets no check: such a channel silently behaves as a rendezvous channel.
- Fix: refuse `capacity < 0` and call `out_of_memory()` when the allocation fails. Better still, grow the buffer lazily.

### H3. A stack overflow inside runtime code that holds a lock deadlocks the program instead of panicking (PLAUSIBLE)
- tasks.c:2290-2325 (`task_fault`, `overflow_landing`), 2328-2350 (`task_panic`)
- Defect: a fault in the guard page is redirected to `overflow_landing` -> `task_panic` -> `task_stop`, and these take `run.lock`, carrier locks and channel locks and call `malloc`/`strndup`. If the overflow happens while the task holds one of those non-recursive mutexes (`run.lock` in `park`/`task_end`, a channel lock in `arms_wait`) or the malloc lock (deep compiled recursion that ends in `strata_allocate` -> `calloc`), the landing code blocks on a lock its own thread holds.
- Scenario: deep recursion whose last frame is inside `calloc` for a new chunk. The landing calls `strndup`, which deadlocks on the malloc zone lock, so the program hangs rather than reporting "the stack is too deep".
- Fix: in `task_fault`, redirect only when the faulting PC is in compiled code (not in libc or the runtime). Otherwise write the message with `write` and `_exit(3)`. Or reserve headroom so runtime entry points cannot overflow (check the remaining stack in `strata_attend`).

### H4. A frame larger than one page can jump the single guard page (PLAUSIBLE)
- tasks.c:620-635 (`stack_new`, one guard page), 2290-2296 (`task_fault` accepts only addresses inside that page)
- Defect: the guard is one page and `task_fault` handles only faults inside it. A compiled frame larger than a page, without stack probes (the LLVM text does not ask for `probe-stack`), writes below the guard into whatever mapping lies there, possibly another task's stack or a heap chunk. That is silent corruption instead of the SPEC 9.10 panic.
- Fix: emit `"probe-stack"="inline-asm"` on compiled functions (the backend), and/or map several guard pages.

## MEDIUM

### M1. Two tasks on one carrier waiting on the same descriptor overwrite each other's watch (CONFIRMED)
- tasks.c:515-532 (`poller_watch`/`poller_forget`), 2471-2488 (`strata_descriptor_wait`)
- Defect: kqueue keys a filter by (ident, filter) and epoll keys a watch by fd. A second `EV_ADD` or `EPOLL_CTL_MOD` replaces `udata`/`data.ptr`, so the first task is never woken. When either task times out or is cancelled, `poller_forget` deletes the other task's watch. On epoll, a read wait and a write wait on the same fd also replace each other.
- Scenario: two tasks on one carrier both `recv` from the same socket with a deadline. One of them hangs until its deadline (or forever when it has none).
- Fix: keep a per-carrier table fd -> list of waiters (read/write) and set the union of interests. Or refuse a second waiter with a clear panic.

### M2. `run_limit` is a process-wide global, while the rest of the "next program" state is per task (CONFIRMED)
- runtime.c:1209-1213, 1319-1327
- Defect: `strata_run_folder`, `strata_run_argument` and the other run settings live in `Outside` (per task), but `run_limit` is a plain static. Two tasks on different carriers that set up runs race on it without synchronisation (a data race). One task's limit is applied to the other's program and then cleared.
- Fix: move `run_limit` into `Outside`.

### M3. `-2^62` is held as a block although it fits the small form, so its hash depends on how the value was made (PLAUSIBLE)
- runtime.c:1438-1453 (`int_of`: `magnitude < SMALL_LIMIT`), 1949 (`strata_int_hash`); backend lower/module.strata:993-996 (`int_constant` tags `value*2+1`)
- Defect: the small range is [-2^62, 2^62). `int_of` boxes any magnitude >= 2^62, including -2^62. This breaks the invariant written in runtime.c:1406-1409 that equal integers are equal words. A literal or `strata_int_from_word` path that gives small-tagged -2^62 then has a different `strata_int_hash` from the computed block form (`hash_mix(17, v)` versus limbs seeded with 19).
- Scenario: a dict keyed by `Int`, with the key `-4611686018427387904` inserted from a literal and looked up from `x - 1` computed at run time: the lookup misses.
- Fix: in `int_of`, treat `negative && magnitude == 2^62` as small.

### M4. Unchecked `malloc`/`realloc`/`calloc` in many places (CONFIRMED)
- runtime.c:1029, 1036 (`file_read_work`: NULL dereference on a helper thread, and the old buffer leaks when `realloc` fails), 1145-1148 (folder names and `strdup`), 1216-1218 (`run_arguments`), 1229 (`file_bytes`), 1777 (`strata_int_text`), 432-433 (leak table); tasks.c:687 (timers), 853 (virtual timers), 1293-1294 (memo), 1338 (shared table), 1386 (roots), 1741 (arms), 1617 (Channel), 2152 (Task), 1968 (Region).
- Scenario: reading a very large file runs `realloc` until it fails, then `fread` writes into NULL+size on a helper thread.
- Fix: route every allocation through one checked wrapper that calls `out_of_memory()`.

### M5. `noted_site` is a global shared by all carriers (CONFIRMED)
- runtime.c:319-326, 871-873
- Defect: `strata_site_note` and `strata_site_take` read and write a plain static from every carrier thread. In a fuzzing build with several carriers, a failing check can print another task's site, or none. It is also a data race (undefined behaviour under the C memory model).
- Fix: make it `__thread`, or keep it in `Now`.

### M6. Debug and report tables use unsynchronised open addressing that never stops when full (CONFIRMED, debug builds only)
- runtime.c:335-342 (`note_site`, 65536 slots, no lock), 522-530 (`count_place`, 16384 slots), `frees_untallied++` at runtime.c:674 (no lock)
- Defect: with STRATA_ALLOCATIONS or STRATA_COUNTS, several carriers race on these tables. Once every slot holds another key, the probe loop never ends and the program hangs.
- Fix: bound the probe, take a lock (or use per-thread tables), and make `frees_untallied` atomic.

## LOW

- L1 runtime.c:633 / 397 (CONFIRMED): the size field is 40 bits (`SIZE_MASK`), and the depth is ORed into bits 48 and up without a mask. `strata_allocate` does not check `words < 2^40`, and `strata_text_new` with a negative `length` gives a 2-word block whose length field is negative. Fix: check both and fail.
- L2 runtime.c:955-961 (CONFIRMED): in `strata_text_find`, `at + wanted` is a signed overflow (undefined behaviour) when `from` is near INT64_MAX. Fix: clamp `from` to `length`.
- L3 runtime.c:1268-1283 (PLAUSIBLE): `waited_within` returns 1 when `waitpid` fails with an errno other than EINTR, leaving `status` uninitialised, which `WIFEXITED` then reads. `milliseconds * 1000` can overflow. Fix: initialise the status and treat the failure as an error.
- L4 runtime.c:1241-1300 (CONFIRMED): the scratch files from `mkstemp` are not `O_CLOEXEC`. Concurrent `strata_run` calls on helper threads leak each other's fds into their children. The early-failure path leaks whichever of the in/out/err fds were opened. The path is fixed at `/tmp`, ignoring `TMPDIR`. Fix: use `mkostemp(..., O_CLOEXEC)`, close on failure, and honour TMPDIR.
- L5 runtime.c:1814-1833 (CONFIRMED): `strata_int_parse` does not validate its input: any byte becomes the digit `byte-'0'`, and a `-` anywhere negates. Fine if every caller validates first; state that as a contract.
- L6 runtime.c:1084, 1156 (CONFIRMED): `strata_argument` and `strata_folder_entry` do not bounds-check their index. Fine as a contract, but the contract is not stated.
- L7 tasks.c:2416-2430 (CONFIRMED): `strata_blocking_call` with a negative `count` falls into the 8-argument case and reads past the array. Fix: also check `count < 0`.
- L8 tasks.c:575-587 (CONFIRMED): in `stack_size_given`, `(size_t)(count*unit)` is undefined behaviour for values above SIZE_MAX, and NaN gets no check.
- L9 runtime.c:1020-1040 (CONFIRMED, Linux): a file that reports length 0 but has content (for example under /proc) is marked failed, because `size != length`.
- L10 Helper and ticker threads have no `sigaltstack` (tasks.c:2353, 1123). A fault there (for example a blocking `extern` that recurses deeply) cannot run `on_fault`. Helper threads also have a zeroed `now_mine`, so an extern that calls back into the runtime gets `now()->heap == NULL`.
- L11 `leave_program`/`exit()` runs the atexit reports while other carriers are still running (tasks.c:445, runtime.c:471): data races in the reports.
- L12 Repo rules: the tasks.c header "What holds, and where it is kept" (tasks.c:93-104) and runtime.c:1406-1409 state facts about the code as prose rather than checked invariants (CLAUDE.md "Comments and docs"). Abbreviated names that go against the "full names" rule: `c`, `n`, `a`, `b`, `q`, `r`, `read_` and others.

## Looked at and found sound
- The context-switch assembly on aarch64 and x86-64 (saved registers, alignment at `strata_boot`).
- Park/unpark: the `woken` flag closes the lost-wakeup window, and the lock order (channels -> run -> carrier) is kept.
- Channel claim CAS and select-arm cleanup. The double `message_drop` in `task_stop` after `arms_wait` is harmless, because `message_drop` zeroes the message.
- Helper completion versus task end: the store happens under the carrier lock.
- Sharing a scope's captures (10.5): the count is touched only by the owner, and the scope holds a root.
- `await` by a task that does not own the handle would race on `adopt`, but SPEC 9.1 (line 2362) forbids capturing a handle, so it is not listed.
- Every runtime symbol the backend and core use is defined.
