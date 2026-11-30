// no block is counted by two threads
law blocks_one_counter(run: Run, b: Block, at: Time, later: Time)
  holds counting_thread(run, b, at) == counting_thread(run, b, later)

// a block in use is never freed
law no_dangling(run: Run, b: Block, at: Time)
  requires reachable(run, b, at)
  holds !freed(run, b, at)

// no block reaches itself
law no_block_cycles(run: Run, b: Block, at: Time)
  holds !reaches(run, b, b, at)

// nothing outside an arena points into it
law arenas_closed(run: Run, a: ArenaId, b: Block, at: Time)
  requires !inside(run, b, a)
  holds !points_into(run, b, a, at)

// frozen blocks reach only frozen and static blocks
law frozen_closed(run: Run, b: Block where is_frozen(it), c: Block, at: Time)
  requires points_to(run, b, c, at)
  holds is_frozen(c) || is_static(c)

// an arena's list never holds the last count of an outside block
law arena_never_last(run: Run, a: ArenaId, b: Block, at: Time)
  requires on_list(run, a, b, at) && !inside(run, b, a)
  holds count_at(run, b, at) > 1

// a Weak never keeps a value alive: its link reads 0 once the Shared's block is freed
law weak_never_keeps(run: Run, w: WeakLink, at: Time)
  requires freed(run, target(w), at)
  holds address(run, w, at) == 0

// freezing keeps the value, and its size
law freezing_keeps_values(v: Value)
  holds freeze(v) == v && size(freeze(v)) == size(v)

// memory never changes a result
law memory_invisible(p: Program, input: Input)
  holds result(run_counted(p, input)) == result(run_model(p, input))

