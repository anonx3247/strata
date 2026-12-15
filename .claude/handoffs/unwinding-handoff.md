
## State 2026-12-15 (later)
Implemented in commit 44a9e0c24 (branch unwinding, origin/blocks-left + origin/main merged). With stage1: mutex_poisoned
and examples/run/panic_unwinds end with 0 blocks under STRATA_POISON+STRATA_MEMORY.
- Cleanups: compiler/backend/mir/unwinding.strata (`routine_cleanups`, made in count.strata `counted_at`), Routine.cleanups
  keyed by the call's `defines`; module.strata `credits_step`. without_passed_along leaves out its pairs' holders;
  under shifts them; shared bodies clear them (gap: releases vary per instance).
- builder.strata: `landing_pad`, `called` (invoke when Place.unwinding), `unwind_stop_function`; main stores it in C
  global `strata_unwind_stop` (NULL = no unwinding, so the seed links).
- tasks.c: Task.unwound/unwinding/closure; task_stop unwinds once; task_panic -> task_stop when unwound.
Waiting for main's go on checks (check, examples, tests, full bootstrap) + measurements; then the PR.
