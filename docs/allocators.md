# Arenas, pools and allocators

Where a program's blocks are made, and what changing it costs. The rules are SPEC.md section 10.3; the code is `core/allocator.strata` and `core/pages.strata`.

By default every block is made in the running task's heap and counted: each place that holds it adds one to its count, and it is freed when the count reaches zero. An arena, a pool or an allocator of your own changes where blocks are made and how they are counted. None of them changes what a program computes.

None of them makes an allocation cheaper. An arena's and a pool's blocks come from the same size classes as a task's, through the same code. What they can save is the counting, the freeing one block at a time, and scattered memory.

## Which one to use

| | arena | pool | your own allocator |
|---|---|---|---|
| form | `a := arena()`, then `a (inputs) { body }` | `p { body }`, `p (inputs) { body }` | `a { body }`, `a (inputs) { body }` |
| counted | no | yes | yes |
| freed | all at once when it closes | each block when its count reaches zero | each block by your `free`, when its count reaches zero |
| the value that leaves | any value | any value, kept in the pool | any value, built on the task's heap |
| saves | the counting and the frees | scattered memory | what your allocator does |
| costs | the walk over the value at the end | a call to `Pool.allocate` per block | a direct call per block; in release builds, about the task heap's cost |

- Use an **arena** for a unit of work that reads its inputs, makes many short-lived values and gives back one result: one request, one file, one frame.
- Use a **pool** to keep one long-lived structure together among everything else a program makes, and to give its memory back as a whole.
- Write **your own allocator** when you need memory from a place the runtime doesn't know, such as a fixed buffer.

## Arenas

```strata
mut growing := arena()
length: Int = growing (size) {
  grown(size)
}
mut growing.close()
```

From `examples/run/arena_in_place`. An arena is an allocator value, as a pool is: `arena()` makes one, `a (inputs) { body }` runs a body under it, and `mut a.close()` gives its memory back. The body sees only the variables named in its parentheses, read-only. It can't change anything outside, send, lock, or `return` out of it.

**How it is built.** The arena's heap takes 64 KiB pages from the shared page pools and gives them all back in one step when it closes. There is no heap switch: each allocation of the body, and of the functions it calls, calls `Arena.allocate` directly, in copies of those functions made for the arena. Its blocks keep their count word but are never counted: inside the body there are no count operations on them and no frees. A list grown by `push` in a loop grows in place. Code that has no copy for the arena, a call through a closure value, allocates on the task's heap instead; `strata advise` lists those calls.

**Destinations.** The value the body gives back is not copied out. The compiler finds each allocation whose block reaches the value, and makes that block in the arena's outer heap from the start: the task's heap, or the enclosing arena's. At the end of the block, one walk over the value counts those blocks, and any of them the value doesn't reach is freed. A block the compiler can't follow to the value (one read from an input, a call through a value, a block made by the C runtime) is copied out when the block ends; `strata advise` lists each such place and why.

**What it costs.**
- About 2,200 instructions for an arena that returns a number.
- One walk over the value at the end. A tree built in an arena took 4.88 G instructions, against 5.94 G when the value was copied out.
- Memory isn't given back until the arena closes, so an arena is not for a long-lived loop.
- `arena(size: mebibytes(8))` reserves that size up front and panics past it; `arena()` grows as it needs.

## Pools

```strata
mut p := pool()
made: []String = p {
  words(count: 100)
}
console.print(f"made {made.len()} words, the last {made.get(99) or ""}")
mut p.close()
```

From `examples/run/pool_block`. `pool()` makes a `Pool`: a heap with pages of its own, inside the running task's heap. Every block the body makes, in the functions it calls too, is made in the pool. The value may hold those blocks and keep them after the body ends.

**How it is built.** The pool's blocks are counted like a task's. A block is freed back to the pool through its page, wherever its last holder lets it go. A value made in the pool stays there when it grows outside the body: a list's `push`, a dict's `insert` and a `TextBuilder`'s `append` take their new block from the heap that owns the old one (`examples/run/pool_growth`). This costs +0.11% instructions on a growth loop.

**Closing.** A pool must be closed (`mut p.close()`), or returned, on every path out of the function that holds it; `check` refuses a path that does neither. `close` requires `p.live() == 0`: nothing made in the pool may still be held. A pool left open by `!` or `?` is given back when its task's heap ends.

**What it costs.** Counting is the same as on a task's heap. Each allocation calls `Pool.allocate`: on `examples/measure/pool_world` (300,000 inserts into a tree among other work) that is 10.94 G instructions, 2.4% more than an earlier version that switched the running heap instead, and lookups take the same time. What a pool gains is the structure's blocks kept on pages of their own, and its pages given back together.

## Writing your own allocator

An allocator is any type that implements `core.allocator`'s `Allocator` contract:

```strata
pub contract Allocator {
  fn counting(self) -> Counting
  fn allocate(mut self, words: s64 where it >= 0) -> s64 where it != 0
  fn free(mut self, block: s64 where it > 16)
  fn live(self) -> s64 where it >= 0
  fn close(mut self)
    requires self.live() == 0
}
```

`examples/run/bump_block` hands out a fixed buffer front to back:

```strata
impl Allocator for Bump {
  fn counting(self) -> Counting {
    Uncounted
  }
  fn allocate(mut self, words: s64 where it >= 0) -> s64 where it != 0 {
    next := raw_load(address: self.buffer, offset: NEXT)
    if next + words > raw_load(address: self.buffer, offset: SIZE) {
      panic("the bump allocator's buffer is full")
    }
    raw_store(address: self.buffer, offset: NEXT, value: next + words)
    raw_store(address: self.buffer, offset: LIVE, value: raw_load(address: self.buffer, offset: LIVE) + 1)
    self.buffer + next * 8
  }
  // free, live and close: see the example
}

mut b := bump(words: 100000)
length: s64 = b {
  joined_length(count: 200)
}
mut b.close()
```

`raw_words`, `raw_load`, `raw_store` and `raw_free` (`core.allocator`) give and use memory outside every heap.

**How it is built.** The type of `b` is known where the block is compiled, so each allocation in the body calls `Bump.allocate` directly, with no dynamic dispatch. Each function the body calls gets a copy of its own (`name|given:Bump`) that takes the allocator as a hidden last parameter and calls it the same way. A copy called through its address reads the allocator once, on entry.

An allocator with no heap of its own gives raw memory. Its blocks are counted like a task's and marked with header bit 28. In the copies, the last holder gives a marked block back through your `free`, called directly. A block held once grows in place.

**The value that leaves.** The body's value may hold blocks. The instructions that build the value allocate on the task's heap, not under the allocator, so the value outlives the block. A marked block still held when the block ends belongs to the allocator, and `close` checks for it (`live() == 0`).

**Temporaries.** A value the body makes and lets go of only after the block ends, such as `ramp(1000)` in `a { in_buffer(ramp(1000), base) }`, is made outside the allocator, on the task's heap, since its `free` is not known after the block. `examples/run/allocator_temporary` shows both cases. A block the allocator made that is still let go of outside its block panics with "a block an allocator with no heap of its own made is let go of outside its allocator's block": that is a compiler bug, not the allocator's.

**What an allocator must do.** The runtime writes each block's header, with its size, in the memory `allocate` gives, so an allocator keeps no size of its own per block. It must:
- give from `allocate` at least `words` words, 8-byte aligned, that nothing else uses until `free` is given that address;
- give in `free` the address `allocate` gave, which the allocator may reuse from then on;
- count in `live` the blocks given and not freed, which `close` requires to be 0.

**What it costs.** On `examples/measure/bump_cost` (a function building a text and a list, 20,000 times), in a `--release` build, the bump allocator takes 1.42 G instructions, the task's heap 1.49 G (-4%). A pool on `pool_world` costs 0.7% less than the task's heap there. A dev build is slower under the allocator (2.06 G against 1.79 G), because the allocator's `allocate` sits in another part and is not inlined.

To give counted blocks that may leave the body, as `Pool` does, an allocator also implements `OwnHeap`, and its `allocate` gives blocks of a heap of its own (`allocate_in`).

## `arc`: values many tasks hold

```strata
shared: []String = arc {
  words(count: 100000)
}
```

From `examples/run/arc_shared`. The value is counted atomically and lives in a heap of `arc`'s, one for each thread. Any number of tasks can capture it, receive it on a channel or get it back from `await` with no copy; the last to let it go frees it, from any thread.

**How it is built.** `arc` is a constant of type `Arc`, an allocator with a heap for each thread. Each allocation of the body, and of the functions it calls, calls `Arc.allocate` directly and is counted plainly while the body runs. At the end one walk over the value switches each block it reaches to an atomic count where it is, the task's own blocks it holds included, with no copy; only a frozen block is copied. A heap holding such a block gives its pages to an `arc` heap when it ends. A plain block's count operations are unchanged: an `arc` block's count is below 0, so the check they already make sends it to the runtime.

**What it costs.** One walk over the value when the block ends, a lookup of the thread's heap per allocation, and an atomic add or subtract for each count operation on it afterwards. On `examples/measure/arc_shared` (1,000,000 texts read by four tasks): 3.03 G instructions, 0 bytes copied, 82 MB peak; sent to each task 4.20 G and 194 MB copied; `frozen` 2.99 G and 149 MB peak, but a frozen value can't leave its block.

## Rules for every allocator block

- `a (x, y) { body }` names what the body reads, as an arena's list does: the body sees only those variables, read-only, and changes nothing outside. Write the `(` apart from the name: `a(x)` is a call.

- The body can't wait or leave: no `await`, `spawn`, `select`, `race`, no arena or other allocator block inside it, and no `return`, `?`, `!`, `break` or `continue` out of it. A function it calls may open a block of its own. An arena's body may wait, and may open another arena.
- An allocator block other than an arena's can't open inside an arena.
- A task can't capture an allocator: its memory belongs to its task.
- Closing an allocator is a duty, as closing a `Resource` is.

## Mutexes

A `Mutex`'s value lives in a heap that no task owns. Which heap is chosen while compiling, by the site that calls `mutex(...)` (SPEC.md 10.8).

- **A bounded site** gives each `Mutex` a heap of its own. A site is bounded when it runs a bounded number of times: at the top level, once per task, or in a loop over a small literal (a list of at most 64 items, or a range of integer literals at most 64 apart). A `spawn` at a bounded site is bounded too.
- **An unbounded site** (in a `while`, a loop over anything else, a recursive function, or a function called through a value) shares one heap per site per thread. A task holding a lock never yields, so one thread at a time allocates in each heap, with no lock. A block freed by another thread goes on its page's remote list, with one atomic operation.

**What it costs.** On `examples/measure/mutex_heaps`, many `Mutex`es made in a loop took 1164 M instructions and 787 MB with a heap each, and take 216 M and 8.2 MB with shared heaps. A few `Mutex`es cost the same as before.

## Tasks

When a task ends and its value is all its heap holds, the heap's pages go to the awaiting task with no copy. If the heap's pages hold more than eight times its live words, the value is copied into fresh memory instead, so the awaiter doesn't keep a mostly free heap. `strata run --copies` shows each copy made between tasks.
