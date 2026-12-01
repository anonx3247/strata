//! Ownership asked for (SPEC.md 10.7, to try; 12.9), and the laws of memory (10.8).

use run_model.{Run, Time, Block, ArenaId, counting_thread, reachable, freed, reaches, points_to, inside, is_frozen, is_static, count_at, held_by_arena}

/// A value with one owner and no count: never copied, only moved with `move`.
pub type Owned[T] = { value: T }

/// Makes a value owned.
pub fn owned[T](_value: T) -> Owned[T] {
  Owned { value: _value }
}

impl[T] Owned[T] {
  /// The value, read without taking it.
  pub fn held(self) -> T {
    self.value
  }
}

// The laws of memory (SPEC.md 10.8), over `run_model`: stated. The runtime keeps them by giving each task a heap of its own, a value that crosses as blocks copied for the task that takes it, and frozen blocks a count that is never changed; the examples run with every freed block poisoned and no block left at the end.

/// No block is counted by two threads.
law blocks_one_counter(run: Run, counted: Block, at: Time, later: Time)
  holds counting_thread(run, counted, at) == counting_thread(run, counted, later)

/// A block in use is never freed.
law no_dangling(run: Run, used: Block, at: Time)
  requires reachable(run, used, at)
  holds !freed(run, used, at)

/// No block reaches itself.
law no_block_cycles(run: Run, any: Block, at: Time)
  holds !reaches(run, any, any, at)

/// Nothing outside an arena points into it.
law arenas_closed(run: Run, region: ArenaId, outside: Block, within: Block, at: Time)
  requires !inside(run, outside, region) && inside(run, within, region)
  holds !points_to(run, outside, within, at)

/// Frozen blocks reach only frozen and static blocks.
law frozen_closed(run: Run, shared: Block, target: Block, at: Time)
  requires is_frozen(run, shared) && points_to(run, shared, target, at)
  holds is_frozen(run, target) || is_static(run, target)

/// An arena never holds the last count of an outside block.
law arena_never_last(run: Run, region: ArenaId, outside: Block, at: Time)
  requires held_by_arena(run, region, outside, at) && !inside(run, outside, region)
  holds count_at(run, outside, at) > 1
