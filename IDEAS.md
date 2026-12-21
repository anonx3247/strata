Ideas for possible future changes to Strata and its tools: not built, not decided. Bugs are in BUGS.md, design problems in ISSUES.md, decisions in REBUILD.md.

## Language

### Richer mocks (user, 2026-12-06)
Removed for now, because the design needs more thought; `mock T` gives only do-nothing methods. Two kinds were tried: a mock that runs its contract's ghost state from what each `ensures` determines (`mock T with Ghost`, #926, merged, then removed), and one giving, for each call, a generated result meeting the method's `ensures` (`mock T with Generated`, #980, closed unmerged).

### Results lent from a parameter, outside core (count work, 2026-12-21)
A function's result is always owned, so a getter that reads a part of what it is given (`fn entry_of(index: Index, key: Id) -> Entry? { index.entries.get(key) }`) gives its caller a holder: the getter dups the part and the caller drops it, even when the caller only matches on it. Core and std can write `lent(…)` (`core.runtime`), which makes the routine give no holder, and `[]T.item` does (`[]T.get` and `Dict.get` giving `Some(lent(item))` was tried in 2026-12: neutral, 0.4% fewer dups, 0.2% more drops, no change in time); a package can't, and a function that returns a lending call's result (as `entry_of` does) gives a holder again. In the compiler's lowering, `entry_of`, `underlying_layout`, `payload_type` and `concrete` are such getters, called on every type a routine meets. Two ways: a result inferred as lent when every path returns a word read out of a borrowed parameter (the counting pass already finds which parameters a routine keeps, the same walk); or a mark on the result type a package may write, checked the same way. Either needs the caller to take a holder where it keeps the value past a change of the parameter, which `lent_slots` does today for core's lending calls. A related limit: a field of a `mut` parameter (`l.index` of `mut l: Lowering`) is never lasting, since any call given `mut l` may change it, though lowering never changes its index: the index passed as a parameter of its own is lasting. (Claude, 2026-12-21)

### A filter written on a value: `xs where it > 0`
The refinement syntax could filter a list. It reads like a refinement type, which may confuse. (user, 2026-11-20)

### A `Where`'s expression read while compiling (grada, 2026-12-16)
`Where[T].view` (SPEC.md 6.7) is a run-time `Predicate[T]`: comparisons of `it` with constants, `&&`, `||`, `!`, and `Opaque` for the rest (the user's option 3, #1685). Strata evaluates while compiling (type expressions, derives), so the tree could instead be a compile-time value: a function whose `Where` argument is known while compiling (section 7.7) reads its tree then, captures as `Captured(index)` nodes beside a run-time tuple of their values, and a library makes one kernel per `where` written, its shape fixed by the source. Needs functions specialised per argument's tree, which only type functions are today. A general tree of core's `Expression` (calls, fields, arithmetic on `it`) could follow either way; it needs a dynamic value type for constants of any type. (user, 2026-12-16)

### A field's type known while compiling bound as a record (2026-12-17)
Inside `for f in T.fields`, the checker takes the field's type for a `Record` wherever one is asked (`generic_is_record`), and lowering checks each instance. A proper bound would come from the type function that makes the fields (`Rows[T, Kept]` makes each of a `Row`), so generic code is checked once, as with `T: Record`.

### More patterns in lambdas
A lambda's parameter is a name: a tuple pattern `((i, x)) -> …` and a nested one `(acc, (k, v)) -> …` are parse errors ("expected a parameter's name"), and typed parameters where a pair is expected are not accepted. Each is a syntax change to ask about. (agent report, 2026-11-25)

### Defaults for refined aliases
`type Port = Int where … = 8080` would give a default to every field or option of that type. The user set it aside. (user, 2026-11-20)

### Structural records: a refinement that implies the bound's
A nominal record's refined field must have the same written type as the structural bound's. Accepting a refinement that implies it would need the solver at check time. (Claude, 2026-11-26)

### One form for builtin calls in printed code
`len(xs)` and `xs.len()` are both accepted. The printer could pick one form (the method form in chains) so code reads the same everywhere. (Claude, 2026-11-20)

### Assurance levels
Per package or module, like SPARK's levels: default (unproven checks run, a broken one panics); checked (a function with unproven contracts gives callers a `Result` with a contract error); proven (the build refuses any unproven contract or partial operation); bounded (termination, stack depth and memory proven too). Open: names, and whether "bounded" is within reach with counted, immutable values. (user, 2026-11-22)

### Two solvers, each for its strengths
Only Z3 is wired in. cvc5 could take the queries holding strings or large Unicode regex classes, which Z3 can't decide, or both could run with the first definite answer taken. (user, 2026-11-20)

### Verification fast enough to run with every check
Two tiers: a fast pass next to the type check with a small budget per query, then a slow pass in the background with full limits and fuzzing. A long-running verification server would keep the tree, the call graph and the verdicts, and re-verify on each change. Open: what an agent sees while the slow pass runs, and whether `edit` waits for the fast pass. (user, 2026-11-20)

### More loop invariants derived from the code
Not derived yet: a prefix fact for a list only pushed to (`take(xs, len(xs₀)) == xs₀`), frame facts for dicts (keys not inserted keep their entries), modular facts of induction variables (`i % 2 == i₀ % 2`), steps by a variable amount, and relevance by data dependence instead of by name. Each removes some written invariants. (Claude, 2026-11-25)

### Quantifiers over a dict's entries
`all(d.items(), f)` is modelled only at the keys the code reads, and `all(d, f)` on a `Dict` or `Set` itself has no overload. A real quantifier over the entries would let helpers over dicts become SMT definitions stated once per query, which examples/tasks needs. Mutually recursive helpers could be seen through the same way (`define-funs-rec`). (Claude, 2026-11-25)

### Solver-made inputs when few random ones pass
Today the solver is asked for inputs only when every random one fails a `requires`. Asking it when the acceptance rate is low, and mutating its models, would help types the solver models that the program has no builder for. (Claude, 2026-11-25)

### State graphs, cheaper
There is no state-graph view. The lab's `view --graph` took minutes and gigabytes on examples/tasks, with most moves unknown. A cheaper one would ask fewer questions per function, give a cheap answer when the solver can't settle one, and bound memory. (user, 2026-11-26)

### Laws under interleavings
A law says what one worker sees alone. Laws over interleaved calls on a `shared` trait would say what holds when workers race. (Claude, 2026-11-25)

### `assumed` for dependencies
A dependency's contracts could be taken as assumed, so a package is verified against them without verifying the dependency. (roadmap, 2026-11-22)

### Revisit the `decreases` defaults
Picked without asking: one clause per loop or function (a tuple for several), stored as the body's first statement, an unproven clause makes the verdict "may not terminate", and the runtime check covers only direct self-calls (mutual recursion has none). Each is easy to change. (Claude, 2026-11-25)

### One keyword for `race` and `select`

(2026-12-09, not decided.) `race` starts each arm as a task, so two `recv` arms can both take a value before the loser is cancelled, and the loser's value is lost; a losing `send` arm may already have delivered. `select` performs exactly one channel operation. Proposal: one keyword, defined as a select over channel operations.

- Channel arms (`recv`, `send`, `clock.after`) are waited on together, and only the winner happens.
- Any other arm is desugared to a spawned task whose result goes to a one-shot channel, so it too is a channel operation, and a losing task is cancelled (its resources close as on any path).
- Ties: first written wins; in test runs the scheduler's seed picks among ready arms, so tests explore orderings.
- Hazard: arm kind is syntactic, so moving `ch.recv()` into a helper turns it into a task arm that can lose a value. The checker warns when a task arm's body can receive or send on a channel. Later, a helper could return the operation as a value (`-> Recv[Job]`, as Concurrent ML's events), which removes the hazard.

## Memory and speed

### Ids typed by their tree, so a child's read needs no bound check (2026-12-21)
`tree[id]` on a `Flat` compares `id` with the tree's node count. `push` and `of_columns` could also hold a rule: every id a node stores is below the node's own id, which is below the count. A read of an id taken from a view of the same tree would then be in range. But a view is lent, says nothing of the tree it came from, and stores its ids as `u32`. So nothing at a read ties the id to the tree, and `verify` can't carry the rule through `Flat`'s reflective rows to the callers. Rows could instead store an id type branded by its tree (`Id[tree]`), given out only by `push` and by views of that tree. A read of such an id would skip the check, and any other `u32` would keep it. The gain is one compare a read: about 5% of the instructions of a pure hash pass with `--whole`, with cycles level. The cost is a type parameter on every id and on every function that holds one. Not built for now. (user's coordinator, 2026-12-21)

### Uniqueness inferred at compile time (user, 2026-12-11: the chosen direction)
Counting stays the language's model, with no annotations. The compiler finds the values that are never shared and treats them as owned: no count operations on them, freed at their last use, changed in place without a check. One analysis replaces three things done separately today: the in-place check (`count == 1` before a write), dup/drop removal in the count pass, and the moves of `Owned`.
- **Unique**, for a value made at an allocation site: it is only moved or lent, never kept twice, and stored only into a unique holder, by move. Lent means the callee does not keep it (`elaborate/keeping.strata` already tells kept from lent).
- **Across calls** through summaries: per parameter, kept or lent; per result, fresh (made in the callee and given back unshared) or not.
- **Generic bodies** made once for many types (`shared_class` in lowering) see no type, so they need a summary per instance or a unique variant of the instance.
- **Measured, not built:** a simple static analysis with per-caller summaries proves sites carrying 32% of count calls unique (REBUILD.md, "After L7").
- `Owned[T]` stays for what must be unique by type (task handoff, foreign memory); inference covers the rest.
- **Measured, then targeted first** (user, 2026-12-15). A slot inference, built behind `STRATA_UNIQUE` on the branch `inferred-uniqueness`, was measured on the compiler compiling itself (trial 3). Dups went from 575,153,688 to 575,093,458 (-0.01%), drops from 909,149,262 to 908,807,741 (-0.04%), and allocations were unchanged at 363.6M. It rewrote 0 of 3,653 count tests, and it raised the build from 211 G to 406 G instructions. The dups are in lookups, results lent from a parameter, and fields, not in slots. The decision is to do targeted changes first: (1) core's `get` lends the slot it finds (`Some(lent(…))`), and a frozen dict's value keeps its region mark; (2) a per-function summary of a result lent from a parameter, so that callers skip the dup (`unrefined`, `substituted_in`). The slot inference stays on its branch, parked for later reuse. Measured next (2026-12-15): `get` lending its slot (`Some(lent(…))`, a boxed `V?` left counted) raised dups from 533.1M to 550.6M (+3.3%) and drops by 2.0%, because most callers keep what they look up, so the dup only moves to them (`syntax.tree.path_of` took `get`'s place among the routines that dup most). It was dropped. Lowering now refuses `lent(…)` inside a result that is a new block (#1601). Then (2026-12-15) a result lent from a parameter, inferred for any routine whose result is always a counted parameter or a word read out of one (branch `lent-summary`, parked). `stored.types.unrefined`, 5.6% of dups, has about 35 call sites, and about 32 of them only read the result. `substituted_in` can't be lent, because it gives back a new type on one path. The inference marks such routines `lends`, and a caller takes its own holder of the result right after the call when an argument is let go then. Three versions each built a compiler that reads a freed block early in compiling itself, so nothing was measured; the baseline was 568.6M dups and 901.8M drops. What a caller must keep alive while it reads a lent result needs a full rule before this is tried again.

### Single owner by default, with views (trial, 2026-12-21)
Every value holding a block has one owner, as `Owned[T]` (SPEC.md 10.7) today; counting stays only in `Arc`, `Ref`/`Weak`, `Atomic` and `Mutex`. `Frozen[T]` and `Owned[T]` fold into it.
- Parameters are borrowed with no mark. A callee that keeps a parameter (`typecheck/keeping.strata` infers it) is given `move x` at the call; `move` is written only on named variables, temporaries move implicitly. Copying is `.copy()`. Plain data copies freely.
- Beyond today's `Owned`: moves per field (`move a.f`, then `a.g` is still usable); moving a name a pattern or `for` binds when the value matched is the function's and not used after; a take from a `mut` place written again before it is read, plus core `take(mut place, left)`; liveness for locals (a borrow ends at its last use).
- `View[T]` (core.memory): read-only access to a `T` owned elsewhere, valid while the owner is unchanged; a read-through wrapper like `Frozen[T]`; a `T` is lent where a `View[T]` is expected with no mark; `.copy()` gives an owned value. A type holding a `View` is scoped: not stored in an unscoped value, not sent, not kept past its source. While a view is live its source can't be moved, changed through `mut` or reassigned. A function's view result borrows from its parameters, inferred from the body (all block-holding parameters when the analysis can't tell). Tasks in a `scope` may capture views of values that outlive the scope. A view is an address, never counted; no lifetimes in the syntax.

The trial (branch `owned-by-default-trial`): `View[T]` and `take` in core; `$STRATA_OWNED=PACKAGE` (with `STRATA_STORE=off`) turns on the owned check for that package (`typecheck/single_owner.strata`), whose sites are errors: a `move` to write, a value read after its `move` or kept while still read (`.copy()`), a take, a view's source moved or changed while the view is read, a result holding a view of a local. Moves of fields and of any value are allowed under it. A `T` is lent where a `View[T]` is expected (`coerce`). A build under the flag lowers the package's routines as owned (`backend/mir/owned.strata`): an in-place update tests no count. Scoped tasks read shared data through `scope move`, which already reads in place with no count.

Measured over core, std and the compiler (sites, 2026-12-21):

| package | move | take | view | share | restructure |
|---|---|---|---|---|---|
| core | 128 | 1 | 18 | 51 | 2 |
| std | 82 | 2 | 17 | 128 | 1 |
| compiler | 9758 | 168 | 2111 | 10649 | 107 |
| total | 9968 | 171 | 2146 | 10828 | 110 |

- Every move site is a last use, so moves inferred at the last use (rule 4) would leave none to write; written moves cost about one per 21 lines of the compiler (9758 in 207k lines).
- Shares are dominated by `String` and `List` values given to `insert`/`push`/built values and read after, and by the kernel's terms (`NamedTerm`, `Term`, `Expression`) put in several lists. The verification kernel alone has 4018 of them.
- Record spreads: 341 sites (251 share, 40 view, 49 move, 1 take). `.push(x)`: 744 sites (388 move, 340 share, 16 take).
- Restructure (110): a variable changed (assigned, moved, or given as `mut`) while a name bound to a part of it, or a value holding a view of it, is still read (`typecheck/lambdas.strata:94-103`, `closing.strata:142-144`, `verification/kernel/translate.strata:6925`, …).

Benchmarks (`examples/owned_trial`, 2026-12-21): instructions retired, median of 7 runs, and peak memory, on an M-series Mac. "Conventional" is the same program with `move` and `View` taken out, counted; "owned source" passes the owned check, lowered counted (`$STRATA_OWNED_COUNTED`) and owned.

| program | conventional | owned source, counted | owned source, owned |
|---|---|---|---|
| list building | 1134.0M, 1.7 MiB | 1134.4M, 1.7 MiB | 1134.6M, 1.7 MiB |
| dict lookups | 1084.6M, 2.3 MiB | 1080.9M, 2.3 MiB | 1080.8M, 2.3 MiB |
| tree rewriting | 257.3M, 3.5 MiB | 309.8M, 3.4 MiB | 309.9M, 3.5 MiB |
| scoped spawn | 1089.8M, 11.5 MiB | 1089.3M, 11.5 MiB | 1092.1M, 11.5 MiB |
| parser | 1153.2M, 3.0 MiB | 1156.8M, 3.0 MiB | 1156.4M, 3.0 MiB |

- The counting pass already leaves almost no count operations in these programs: their own routines hold 0 to 7 `Dup`s and no `Unique` at all, so the owned lowering gives the same code. What is left is the `Drop`s (11 to 32 each), which free at a count of one.
- Writing `move` on a match binder (`doubled(tree: move left)`) costs 20% in tree rewriting under counting; not yet looked into.
- The compiler can't pass the owned check, so its bound is measured instead: a one-stage self-build (`strata build compiler`, sampled every 1 ms with `sample`) spends 10.7% of its busy samples (24% of those in the compiler's own code, the rest being LLVM and malloc) in count operations: `strata.drop`, `strata.dup`, `strata_release_last`, `strata_dup`, `counted_once` and the `$release` routines. The frees those drops make (3.3% more) would stay. So owned by default could save at most about a tenth of the compiler's time, less what freeing at the last use still costs; nothing measured here says it would reach that.
- So, measured: single ownership buys no speed or memory over today's counting on these programs. Its case is the costs it makes visible and the counts it would let the runtime drop (the count word, atomic counts across tasks), not instructions.

### Allocators as values: what is left (user, 2026-12-10)
SPEC 10.3 has the `Allocator` contract, `pool`, `arena`, `frozen`, destinations, growth in place and the duty to close. Left:
- `arc`: an allocator that counts with atomics, for values several tasks hold and release.
- `arena (inputs)` with no braces as an allocator value, held for its whole life, passed, stored or put in a `global`.
- A frozen value (`snapshot := frozen (routes)`) as the answer to SPEC 10.4's republished snapshots.
- Whether an arena's inputs may still be changed in place while the arena lives.

### Module laws as invariants (user, 2026-12-10)
SPEC 2.3 and 6.9 make a `global mut` a state capability of its module. Left as an idea: a module's laws as invariants of its state, holding at every entry to and exit from a `pub` function (as class invariants do in Eiffel and Dafny), and the full set of state a function changes inferred and shown by `view`.

### Self-compile in under a second
`check` after a one-function edit is under a second; `build` after one is about 4 s. Left: keep resolver errors, lint and unused-definition results per definition; decode lazily or hold the trees in a long-running process; keep each definition's expanded and typed tree by its key; make `unique` and `kept_by` incremental over the call graph; reuse each function's IR; link packages with C through lld; compile std's library in parts. (user, 2026-11-24)

### Less counting
Ideas not built: values of types whose values are all constants (enums) as immortal; a dict lookup that returns a borrowed slot instead of an `Option`; arenas for decoding and compile-time values; string interpolation as one runtime call; tracking fields in the static uniqueness analysis; moving a variable at its last use (needs liveness). (Claude, 2026-11-24)

### Lanes for growing lists
After Goose: a list grown in a loop gets its own bump area, so it stays at the top while the loop's other objects go elsewhere. Large lists outside arenas are also not handled. (coordinator, 2026-11-26)

### Lists sized from the loop that fills them
A list made empty before a loop that pushes onto it in most iterations is made with room for the loop's count (`len(xs)` of a `for` over `xs`, `b - a` of a range), so it is never grown. Pushes under a branch still count: room for the count is at most one oversized block, freed or shrunk when the list is done. Growth itself stays lazy: a buffer grows only when a push finds it full (as the lab does: `list_push_owned` checks `used == cap` before writing), so filling a list to its capacity and emptying it never reallocates. (user, 2026-11-27)

### Interned names in the compiler (parked, 2026-12-16)
Names (`Routine.name`, `CallNamed`, LLVM and Mach-O symbols, tree names, module paths) as `Symbol` (a distinct `u32`) indexing one table, so dict keys are words. Parked: a sampled cold self-build (11.7 s wall, 45 s CPU) spends about 1.2% of the compiler's own CPU on text work (text hashing, equality, text-keyed dict lookups, joins) under the MIR and backend, about 4.2% in the other phases, 2.8% overall; allocation and counting called directly from text functions are about 2% of those calls. Not worth a rewrite on its own; it is groundwork for flat trees and MIR, which would key on it. The plan if taken up: a frozen base table built before the parallel phases and read-only after, each lowering task interning new names in a local table numbered past the base, `merge_lowered` renumbering them in order as it does texts. A spec with proven `text_of(intern(t, s)) == s` and "an interned symbol keeps its text" is on branch `interned-names` (#1712); "interning one text twice gives one symbol" needs the index invariant (each text on its hash's probe path), perhaps easier with separate chaining. (Claude, measured 2026-12-16)

### Flat and interned representations by derive
A sum type keeps its meaning in code (`type MyTree = Atom | Children(List[MyTree])`, built with constructors, taken apart with `match`, recursion as usual), and a derive picks how it is stored:
- `derive Flat`: the nodes of one tree in arrays, one entry per node in postorder (a tag array, a payload array, children as index ranges into a child array). A value of `MyTree` is a handle: the tree's arrays (counted once, as one block) and a node index. `match t { Children(cs) => … }` reads the tag at the index and gives `cs` as a list of handles into the same arrays; constructors append to the arrays of the tree being built, children first, which is the order a bottom-up build makes them anyway. Costs: a subtree is never changed in place (a change copies the path to the root, or rebuilds); keeping one small subtree keeps the whole tree's arrays alive.
- `derive Interned`: each distinct value stored once in a table; a constructor looks its value up before making it, so equal values are the same index and `==` is one comparison. For names, types and prover terms; diff, merge and the prover then compare subtrees in one step.
- Both are representation, not type: the derive generates the constructors, the pattern readers (the views `match` uses) and `Eq`, and proves them against the plain sum's (`match` on a flat value gives what it would on the plain one), so code and proofs never see the difference.
- Parallel: a frozen flat tree is read by any task without counting. Built in parallel, each task fills its own arrays and a join concatenates them, shifting the indices; an interned table is sharded by hash, or each task interns locally and a merge renumbers.
- Known in other systems as data-oriented ASTs (Zig's compiler, Carbon), struct-of-arrays layouts, and hash-consing. Without this, `derive Tree` gives only the traversal interface (fold, rewrite, find over the plain layout). (user, 2026-11-27; L6 for the derive, L7 for the layouts)
### GPUs through `extern c`, then generated kernels (user, 2026-11-29; direction, not in REBUILD.md)
The PyTorch route first: Strata orchestrates, and precompiled libraries do the GPU work (CUDA's runtime, cuBLAS and cuDNN have C APIs; Metal and MPS on macOS through a small C shim, since their APIs are Objective-C). Big operations then run at full speed whatever the host language, and Strata's compiled calls cost less per launch than Python's. Arrays cross `extern c` as a pointer and a length (SPEC 11.1). Needs: freeing a handle when its last reference goes (a device buffer's `cudaFree`), which `extern c type` handles can't do today; `blocking` (#714) on the calls that wait for the GPU; Linux for CUDA (macOS arm64 only today). Shapes as value type parameters make a mismatched `matmul` a compile error. Later, Triton's step: kernels written in a restricted Strata subset (no allocation, no counting, no runtime calls; numbers, fixed arrays, records and loops, close to `noalloc`) compiled through LLVM's NVPTX, AMDGPU or SPIR-V backends; Apple publishes no backend for Metal's AIR, so Macs would go through generated Metal source. Low-precision floats (f16, bf16, FP8) matter there: `Float[e, m]` beside it.
First trial: a packed `[]Float` crossing `extern c`, a free function run when a handle's count reaches zero, and `Array.matmul` through Accelerate's BLAS or MPS on this Mac, timed against a plain Strata `matmul` and NumPy.

### A Strata front end over PyTorch's libraries (user, 2026-11-29; long-term direction, after the GPU entry)
Keep PyTorch's kernels and C++ core (ATen and autograd, in libtorch) and give them a Strata front end, so models move between Python and Strata.
- **Generated, not hand-written:** every operator is described in `native_functions.yaml` (about 2,000). A generator writes a thin C wrapper over libtorch's C++ API (catching C++ exceptions and returning error codes) and the `extern c` declarations, as Rust's tch-rs does. A new PyTorch release is a regeneration.
- **Models in and out:** weights as safetensors (a JSON header and raw bytes), read and written in plain Strata over packed arrays. Whole models as TorchScript or `torch.export`/AOTInductor programs, loaded and run through libtorch. A model defined as Python code (an `nn.Module` subclass) can't come over, only its exported graph and weights.
- **A 1:1 API:** the operators come from the generated layer; `torch.nn`, the optimizers and the data loaders are Python over those operators, and would be rewritten in Strata.
- **What Strata adds:** shapes and dtypes as type parameters (`Tensor[Float32, [B, 784]]`), so a mismatched `matmul` is a compile error and index bounds are proven. The design work is each operator's shape rule (broadcasting, reductions, reshapes) as a type, with an escape for shapes known only at run time.
- **Needs first:** a handle freed when its count reaches zero, and C++ exceptions turned into `Result` (lab-trials-2 trials 17 and 18). libtorch is about 1 GB, with an MPS backend on macOS.
- **Order:** packed arrays and BLAS/MPS; safetensors in Strata; generated bindings with tensors as handles; a TorchScript or exported model run on the Mac's GPU against Python; then the typed layer; then `nn`, optimizers and a training loop in Strata.
### The runtime optimized with the program
The runtime is a native object linked into each program, so its calls are never inlined. LTO of the runtime into the program would need bitcode parts and LTO at each link. (Claude, 2026-11-25)

### SIMD, left open after SPEC §12.13 (user, 2026-12-07)
`ROA`, `Vector`, chunks and `Lanes` are in SPEC §12.13. Left open:
- `Add` and the other operators on `Lanes[T]`, lifted field by field from `T`'s own, so `points[c] = points[c] + offsets[c]` works on whole rows.
- Overflow checks on machine integers, vectors included (user, 2026-12-14): proven away rather than checked at run time; where not proven, a `strata.toml` setting may allow plain wrapping instead of a check. Full safety is `Int` and `Real`.
- A record mixing field widths (`f32` with `f64`): `Lanes` takes the widest field's width; whether another choice is ever better.
- Choosing a width while running, for one binary on several CPUs: written by the program as a `match` on `cpu.features()`, never generated.

### Cancelling a `blocking` C call
A `blocking` `extern c` call (#714) runs on a helper thread while its task is parked, and runs to its end: cancelling the task waits for it. It could be cancelled through a hook the declaration names (as `sqlite3_interrupt` does for SQLite), or by leaving the helper to finish alone while the task unwinds. (green-tasks merge, 2026-11-29)

### Logging as a value
(user, 2026-11-27) `dbg e` is built (SPEC 2.8). Left: `Logger`, a buffer of entries made anywhere (`log := Logger {}`) and passed as `mut log: Logger` to what logs. A function that logs stays pure, and its signature shows that it logs. Nothing is written until a function with a capability does it (`files.append("app.log", log.text())`). A task logs into its own `Logger`, and the parts are joined when the tasks finish.

### Supervision beyond one task
`supervised spawn` is built (SPEC 9.2). Left: memory budgets per supervised task (running out as that task's panic), restart helpers in std (one-for-one, all-for-one), supervised scopes, and cancelling every blocking I/O call. (user, 2026-11-22)

### Proofs about allocation and copies (user, 2026-12-04; replaces "Cost of a function" and "Fully in-place functions")
Facts about memory a function uses, proven, in three levels from cheapest:
1. **No allocation** (`noalloc`, today only a C author's unchecked promise on an `extern`, SPEC 11.1; Koka's `fip` its strict form, constructors reusing what an input gave up). A fact about the counted MIR: no allocating instruction, every callee `noalloc`. Checked statically on the MIR stage types (no solver, no run-time cost); a failure names the instruction and its source line.
2. **No copies** (`inplace`): every `Unique` in the function is proven held once, so no copy happens at run time. Needs the static held-once proof that `update_in_place` wants; a failure names the value held twice.
3. **Bounds:** a contract over a ghost count of bytes allocated, `ensures allocated <= 2 * len(xs) + 64`, with sizes from the MIR's layouts; loops need invariants over the count. RAML (Hoffmann's automatic amortized resource analysis) shows bounds polynomial in input sizes can often be inferred; time bounds ("cost of a function": terminating but exponential) the same way, counting steps.
- **O notation as a contract** (user, 2026-12-04): `ensures allocated in O(len(xs))`, `ensures steps in O(n log n)`. Solvers are poor at "there exist constants", so the tool infers a concrete bound (`16 * len(xs) + 48`), proves that, and keeps the constants as the O contract's evidence; a hand-written concrete bound is the fallback.
  - Unproven, it is fuzzed by measurement: run many sizes and shapes, fit the growth (trend-prof, Aprof). One large value proves nothing (a naive quicksort is quadratic only on sorted input), so this stays a fuzzed verdict, never proven.
  - Time needs a unit (MIR steps, calls, or comparisons for a sort, the easiest). `log` comes from recurrences (`T(n) = 2T(n/2) + n`), solved by the master theorem or Akra–Bazzi (verified in Isabelle by Eberl) as one std lemma the kernel uses.
  - Size needs a measure: `len`, a derived `size` for trees (the one `decreases` uses).
  - Order: concrete bounds (allocation, comparisons); inferred constants for polynomial O; recurrences for `n log n`.
- Prior art: Koka `fip`/`fbip`; RAML; Liquid Haskell's amortized complexity; time and space credits in Iris and CFML; SPARK and Ada's `No_Allocators`; Zig's explicit allocators. Rust, Lean, Dafny, Verus and F* prove nothing about allocation.
- These are facts about compiled code, so they hold for one compiler (stamped like any proof). Until §10's compact layouts land (every record and `Some(x)` is a heap block today), little passes level 1.

### Specifications that matter: suggested laws, unused contracts, weak specs (user, 2026-12-04)
Benchmarks of agents writing verified code (vericoding, arXiv 2509.22908; "Verified but Vacuous", 2611.05590) find the weak point is the specification, not the proof: agents forget laws, write contracts nothing needs, or write ones too weak to mean anything. Contracts belong where something uses them, not on every function: refinements cover most input restrictions.
- **Suggested laws** (`strata suggest`, on demand). From a function's examples (SPEC section 2, `example`, built late) and its shape, `strata` proposes laws an agent would miss, each only if fuzzing finds no counterexample and the examples agree, proven ones first:
  - from shapes: inverse pairs (`encode`/`decode`, `parse`/`print`: a round-trip law), idempotence (`normalize`, `sort`, `dedupe`), length kept (`map`, `sort`), the output sorted or a permutation of the input (`sort`), commutativity and associativity of a binary operation on one type, monotonicity;
  - from examples: a generalisation of what the examples share (`clamp(5, lo: 0, hi: 3) => 3` gives `clamp(x, lo, hi) in lo..=hi`).
  - Prior art: QuickSpec, Hipster, Daikon (invariants guessed from runs).
- **Unused contracts** (`strata audit`, on demand, never in every `verify`). The prover records which facts each proof used (the unsat cores section 8 keeps), so:
  - an `ensures` no proof in the package uses is reported: removed for a private function; for a `pub` one it is a promise to others, so reported as unused here only;
  - a `requires` the body proves without, and that guards no partial operation, is reported for removal;
  - a refinement implied by the type or the other contracts is reported as redundant.
- **Checks nothing relies on.** A contract left unproven is checked at run time so that what relies on it stays sound. When nothing relies on it (no proof uses the fact, no partial operation needs it), the check buys nothing: `audit` reports it, and `build` may leave it out. Validating input is not a contract's job: that is a `Result` (errors are values).
- **Weak specifications** (`audit --strength`). Mutate a function's body (flip a comparison, drop a branch, return an argument): if every contract, law and example still holds for a mutant, the specification doesn't pin the behaviour that mutant changed, and `audit` shows it. Catches `ensures true` and its subtler kin.
- **Contracts that restate the body.** An `ensures` that is the body again (after inlining, the same normal form: `fn is_adult(p) -> Bool ensures result == (p.age >= 18) { p.age >= 18 }`) proves nothing and is reported for removal, whatever the return type. Not a ban on `ensures` for `Bool` functions: an `ensures` that gives a simpler reference for a faster body (`binary_search(xs, x)` with `ensures result == xs.contains(x)`), or a one-way fact (`result ==> overlaps(a, b)`), is the point of a contract.
- **Helpers not worth a name.** A private function used once (or twice), whose body is one short expression and which has no contract or law of its own, is reported with an inline rewrite (`fix --inline`), as the rule against trivial constructors does.
- **Checks as dear as the work.** An unproven contract checked at run time can cost as much as the function (a permutation check after a sort, a property over every pair). `audit` estimates each check's cost from its loops against the body's and reports the dear ones, each with the choices:
  - prove it (the obligation is shown as a hole);
  - check it only in tests and debug builds;
  - assume it: written `assume`, an unproven fact taken on trust like an `extern`'s contract, listed by `audit` and in a release's certificate as trusted, never silently.
- **What "vacuous" means: one test per kind.** A contract of `f` is a predicate on its inputs and result. Each kind has a check the prover can run:
  - *proven from nothing*: the assumptions contradict (a `requires` no input meets, an unreachable branch). Check: the unsat core holds only assumptions; or `assert false` proves there (Dafny's `--warn-contradictory-assumptions`).
  - *true of any body*: the `ensures` holds when `f`'s body is replaced by an arbitrary value of its type (`ensures len(result) >= 0`). Check: prove it with the body havocked. It says nothing about `f`.
  - *vacuous in a part* (Beer et al., Kupferman and Vardi, for temporal logic): a conjunct or atom can be replaced by `true` or `false` and the proof still goes through. Check: replace each in turn.
  - *the body again*: equivalent to the body and no simpler (cost, size). Check: equivalence by SMT plus a size comparison.
  - *weak*: wrong bodies satisfy it. Check: structural mutants that survive (nl2postcond's completeness, SpecFuzzer). Its strongest form: does the spec determine the result? Check `S(x, a) && S(x, b) ==> a == b`; if not, the counterexample shows which part of the result is free ("the order of `result` is unconstrained").
  - *unused*: no proof uses it (unsat cores; Tomb's static coverage). *Redundant*: implied by the rest (Dafny's `--warn-redundant-assumptions`).
- **A witness for every contract.** Each `requires` comes with a call it refuses and each `ensures` with a mutant body it rejects, shown with the contract (Kupferman and Vardi's "interesting witnesses"). An agent writing a contract sees at once whether it bites: "this `ensures` also accepts `fn sort(xs) = xs`".
- **Examples check the spec both ways.** Every example must satisfy the contracts (soundness), and the same example with its expected value changed must break them (completeness at that point). Cheap, and it ties examples to laws.
- **Contracts asked for by callers (abduction).** When a caller's proof fails for want of a fact about a callee's result, the prover proposes the weakest `ensures` on the callee that would close it, and proves it in the callee. Contracts appear where they're used, the counterpart of "unused".
- **Laws expected from traits.** A trait lists the laws its implementations usually have, as suggestions, not obligations: `Add` associativity and commutativity, `Mul` with `Add` distributivity, `Ord` totality, `Hash` agreeing with `Eq`. Each is fuzzed, then proven or offered; a refuted one is written down as an anti-law (`law not commutative for Concat`), so it isn't suggested again and readers see it.
- **Lazy laws and free theorems.** A generic law over a shape (`law [T, F: Fn(List[T]) -> List[T]] ...`) applies to every function of that shape without being written, and the prover pulls it in when a proof needs it. Parametricity gives many for free (Wadler, "Theorems for free!"): a generic `f: List[T] -> List[T]` commutes with `map`. Each lazy law a proof used is a suggestion to write it explicitly.
- **Proven laws as optimizations.** A proven equation is a sound rewrite: an e-graph saturates with the package's laws and picks the cheapest form by cost (egg). GHC's `RULES` do this unproven and fragile to inlining; here only proven laws are used, on user types as well as numbers (`map f . map g` fusion, a `Matrix` distributivity).
- **Theory exploration** (QuickSpec, Hipster, TheSy): enumerate small equations over a module's functions, test them, prove the survivors, and offer the ones not already implied. The source for suggested laws beyond shapes and traits.
- **Business theorems: small because they're about a model and are properties, not functions** (user and Claude, 2026-12-04, after spolu's question: business theorems risk being as long as the code). Don't formalise what the code computes; formalise the shapes that stay one line whatever the code's size: conservation (nothing added is lost or doubled), one-way states, never lost (a paid order is never deleted), agreement (the total shown is the sum of the lines), authority (only checkout charges), idempotence (a retried `pay` charges once), eventual outcome (every paid order ends shipped or refunded). Formulas that *are* the logic (pricing) get fences (never negative, discount within the total, monotone in quantity) and examples. Tools: states as members of a sum with transitions as functions between them; ghost state and trait-level `ensures` with `old` (exist); capabilities for authority; eventual outcomes checked at run time when unproven.
- **Laws about the program: `core.reflect`.** No new kind of law: a law whose `holds` calls compile-time reflection is evaluated while compiling, the static rung of the ladder.
  - `core.reflect` reads the package's definitions as values, as type values already are: `functions(module)` with their signatures, `callers(f)`, `calls(f)`, `transitions(T)` (the graph of functions from one member of the sum `T` to another). Like `key_of`, they exist only while compiling, and reading them makes the law depend on those interfaces, so stamps re-check it when a function is added or its signature changes.
  - `law no_way_back holds !transitions(Order).reaches(Paid, Cart)`; `law only_checkout_charges holds callers(Payments.charge).all(f -> f.module == "shop.checkout")`; layering (`domain` never imports `http`). Prior art: ArchUnit, CodeQL.
  - A closed world is needed: a law about a sum's transitions holds for all code only if its members' constructors are private to their module; `check` refuses one about a type anyone can build.
  - **Provenance and singletons** (user, 2026-12-04): `constructors_of(T)` (functions whose body builds a `T`), `holders(C)` (functions given a capability `C`), `call_sites(f)`, `runs_once(site)` (not in a loop, a recursive function or a spawned task, reached once from `main`).
    - Only one entry point: `law only_parse_builds_ast holds constructors_of(Ast).all(f -> f == key_of(parse))`, with `Ast`'s constructor private (closed world).
    - Provenance by composing them: `Ast` only from `parse(Tokens)`, `Tokens` only from `join([]TokenChunk)`, chunks only from `lex`, and `holders(Files)` only in `compiler.lex`: every `Ast` comes from what the lexer read. Parallel lexing makes chunks, a different type; only `join` makes the one `Tokens`.
    - One at a time: `Owned[Tokens]` (moved, never copied). Created once per run: `law tokens_made_once holds call_sites(join).len() == 1 && runs_once(call_sites(join)[0])`. Counted values can't be "one": `t2 := t` is the same value held twice.
  - Types aren't identities: `Paid -> []Item -> Cart` goes back through the items. Either `reaches` follows every type, or the real property (per order id) is a ghost law on the store (`rank(self.status[id]) >= rank(old self.status[id])`). The structural law catches design mistakes at once; the ghost law states the business fact.
- **Measuring it:** once the rebuild compiles, run a vericoding-style set (a slice of arXiv 2509.22908's Dafny and Verus tasks, translated) with agents in Strata, Dafny and Verus: success, proven fraction, vacuous-spec rate, cost.

## Tools

### Partial work and diffs on the store (user, 2026-12-11)
The store is built as a cache derived from the text (SPEC 4.5). Left:
- `view`, `edit` and `check` of one definition reading only it and what it depends on from the store, not whole modules.
- Structural diffs: two versions compared definition by definition (renamed, moved, changed), the unchanged ones skipped by hash.

### Working on code: editor sessions, a canvas, and todos on nodes (user, 2026-12-01)
- **Edit sessions with a language server.** `edit --editor` writes its text to a session folder (`.strata/edit/`), with each file's source map: text range → `NodeKey`, and the hashes it was printed at.
  - A `strata lsp` reads these files. Go to definition prints the target's module into the session and jumps there. Hover shows the type, contracts, docs and verdict.
  - Diagnostics run `edit`'s path in memory as you type. Semantic tokens carry the "unusual impl" colour, and inlay hints show inferred types.
  - Code actions work on the subtree under a selection: generalize, rename by id, fill a hole, expand a derive, move, verify. An action that doesn't check leaves the buffer as it was.
  - Saving goes through `edit`, all or nothing. A definition changed underneath since it was printed is merged node by node, as `merge-file` does, and a conflict becomes a hole.
- **A canvas for the person, not a shared workspace.** The agent edits as it does now, mostly out of sight, since most of its edits are details the person doesn't care about. The canvas shows what is relevant to the person, as slices:
  - heuristics by default: what a definition refers to and what refers to it, top-level entry points with their call trees folded, and the structure-aware folding above;
  - plus what the agent is taught to bring up: a new trait, a changed signature, a law it can't prove;
  - plus what the person pins.

  - **automatically, from the agent's own words**, with no work by the agent. A name in backticks or a code example in its messages is matched against the definitions in scope, ranked first among those it changed in this session. Each match is drawn on the canvas as the message appears: "I changed `foo`" brings up `foo`, with its change.

  **A timeline.** The canvas keeps every state it showed, each tied to the message or change that caused it, so the person can step back to what it showed earlier and forward to now.

  It updates live from the stored hashes. Nodes in view blip when they change, and changes out of view gather in a short list. A tour is a sequence of slices. The person can type in it, rename and run actions, all through `edit`.
- **Todos on nodes, like holes.** A request about a piece of code is a todo attached to its node: "prove this", "rename to `withdraw`", "take a `Duration` here", "implement".
  - **Where they come from:** written in the canvas or the editor on a selection, or made by the agent from a spoken or typed message ("prove these three, rename that"), each placed on the node it is about.
  - **What's in one:** its text, who asked, and a kind where one fits (`prove`, `implement`, `rename`, or free text).
  - **Anchored to a `NodeKey`**, so it survives edits and renames. It sits in its own table beside `comments`, outside every hash.
  - **In text** it prints as a marked comment above its node, so writing one in the editor adds it.
  - **`strata todos`**, like `strata holes`, lists them with their node's goal and context. An agent works through them, alone or by subagents: `prove` climbs the ladder (`auto` first, then a subagent writing the proof) and pings when done.
  - **When one is done**, it is removed by the change that does it, so git's history shows what each request became. The canvas shows open todos on their nodes and marks the ones done since the person last looked.
- **Todos are committed** (user): they reach whichever agent or person picks up the work, and the open list is part of the project's state, as holes are.
- Open:
  - how an agent learns what the person wants on the canvas (notes in the project? rules learned from what the person pins?);
  - the first experiment: `strata serve` showing one module's slice with todos, `implement` and `prove`, and blips.

### Fuzzy pickers: the rest (user, 2026-11-28)
`view`, `doc` and `refs` with no target, and `find` with no text, open `fzf` at a terminal, previewed by `strata`. Left:
- `strata edit`: pick a definition and edit its text in `$EDITOR`, stored on save as `edit` stores what it is given.
- Keys in the picker: `ctrl-r` references, `ctrl-c` callers, `ctrl-t` tests and laws that mention it.
- Pickers for `log` and `tour` once those commands exist.
- A numbered list, or a matcher in Strata, when `fzf` is not on the PATH.

### Structural search and rewrite: `strata search`
A pattern is Strata code with holes (`?x`, `...`, `(?x: T)` for a typed hole), with `--where` conditions on types, regexes and modules, `--text` over strings, comments and docs, and `--rewrite` that previews and applies an edit. Saved rules in strata.toml could run in `check` as lint. Names in a pattern mean what they resolve to. (user, 2026-11-24)

### Fault locations
Runtime faults could print each frame as a location (`DEF@HASH/PATH`) shown as code, with `view --last-fault`, `--trace` saying where each call came from, and refutations naming the failing call's place. Needs paths carried through desugaring and instantiation. (user, 2026-11-24)

### Undo and rebase on trees
Undo a change as a three-way merge with the roles turned (`tree.merge(after, now, before)`), per log entry or per node change. Rebase a branch by replaying each commit with the tree merge, conflicts as holes, `strata rebase --continue` once filled. The user said later, not now. (user, 2026-11-26)

### Better tree merges and history
Pair definitions by stable id instead of similarity, so a rename on one side and an edit on the other merge node by node. Keep both sides' items when both add to an unordered list (methods, fields). Show a conflict's three sides apart and pick one with `strata resolve --ours/--theirs NAME`. A `revert` that keeps later changes (three-way), and `history` that follows `strata move`. (user, 2026-11-26)

### Live edits to a running program
No live edits are built. The lab swapped function bodies. Beyond that: edits that change types, with values converted (a record gaining a field with a default); changes to `main` taking effect at its loop's next pass; edits sent straight to the running process; watching dependencies; a swap waiting only for the changed functions' proofs. (user, 2026-11-24)

### References by hash and a names table
Unison's model: definitions stored by hash, references by hash, names in a separate table. Renames become free, merges of new code can't conflict, and several agents can add to one module at once. Open: how it relates to module files, and how a hole keeps what it replaced. (user, 2026-11-20)

### Agents working side by side
`--json` is on `check`, `view` and `edit`. Left: `--json` on every command, trace queries, and scoped workspaces with leases so several agents work on different slices at once. The CLI is the agent API. (roadmap, 2026-11-20)

### A Strata IDE
The viewer as a desktop app speaking ACP, so agents run inside it, with a Strata MCP server giving them structural tools (slices, check, edit, rename), and live marks of where each agent is working. Idea stage. (user, 2026-11-20)

### Docs: checked examples and links
Compile and run the examples in doc comments; link a signature to the types it names; print links between pages as `strata doc PAGE#ANCHOR`; full-text search over the pages; pages for core's builtins. (user, 2026-11-25)

### Tour: jump, wrap, HTML
Once `strata tour` exists (REBUILD.md, "After L7: tools"): jump to a definition by name, wrap long lines instead of cutting them, and render a tour as HTML. (user, 2026-11-26)

### Faster decoding of store entries
A built-in string table shared by every entry of the store's tree codec (`Int`, `List`, `self`, …) with fixed indices, and a flat tree (nodes in arrays, children as indices) freed in one go. (user, 2026-11-20)

### Viewer hints
There is no viewer. In one, holding a key could show hints: a type expanded into its members, parameter names at a call. (user, 2026-11-21)

### Proven disjoint writes across tasks (user, 2026-12-16)
Several tasks write to one value at once, each to its own part, with no lock, because `verify` proves the parts disjoint. Built: `modifies` footprints with field, item and range places (SPEC.md 2, "Footprints"), and the scoped split (SPEC.md 9.6, "Split among a scope's tasks", #1761), ready for programs. The compiler has no case for it (2026-12-17): it takes no `Mutex`, and its parallel walks go through `parallel.spread`, which shares context and items as `Arc` and moves each run's results back with its heap, with no copy. A split there would save little, and each callee (`finished_at`, `counted_at`) would first need proofs that it stays within its item, which `verify` doesn't find for bodies that long. Open: the held-once proof that would replace the run-time walk (SPEC.md 9.6, "Counts"), and walking ranges of counted items.

```strata
type World = { types: TypeTable, names: NameTable, modules: []ModuleState }

fn settle_types(mut world: World) modifies world.types { … }
fn settle_names(mut world: World) modifies world.names { … }
fn walk_module(mut world: World, i: usize) modifies world.modules[i] { … }

scope {
  spawn settle_types(mut world)            // footprints {types} and {names}: disjoint
  spawn settle_names(mut world)
}
scope {
  for i in 0..world.modules.len() { spawn walk_module(mut world, i) }   // {modules[i]}, distinct i
}
```

- **Footprints** (built). `modifies` lists the parts a function may change; every other part of its `mut` parameters is proven unchanged, as an `ensures` (`p.g == old p.g`), and callers take it as a fact. The obligation is found the way #1663's loop field havoc finds a loop's written fields, but proven rather than inferred: a write outside the footprint is an unproven `ensures`.
- **Footprint places to add.** `xs[i]` (one element); `xs[a..b]` (a range, e.g. `N*i..N*(i+1)` for a chunk per task); a field of each element (`modules[i].state`). Two places are disjoint when their field paths part, or their indexes are proven distinct (`i != j`), or their ranges proven not to meet (`b1 <= a2 || b2 <= a1`): each a query to the prover over the spawns' arguments, with the loop variable's distinct values as the hypothesis for spawns in a `for`.
- **Read-only first** (user, 2026-12-16). `scope move a { … }` (SPEC.md 9.6) hands a plain counted value to a scope's tasks read-only, with no count change; `scope move mut x` with proven disjoint footprints is the next step and reuses it: the lent copies' counting, and the check that nothing keeps a part.
- **Function values under `scope move`** (2026-12-16, undecided). A task of a `scope move` that calls through a function value given a moved value (`spread`'s `work(context, at, item)`) counts the call as keeping it, so `spread` can't use `scope move`: `work` is a parameter all the way from `spread`'s caller through `spread_fold`, `queued_fold` and the task to `run_of`, and is a known named function only at that caller. Two shapes were weighed:
  - (a) **Conditional keeping.** A parameter is kept, or kept only if a function parameter `w` keeps its argument `i`; a `scope move` that meets such a condition makes it a requirement on `w`, carried to callers and decided where `w` is a named function (refused if that function keeps it). The backend copies the routines on the way (`f$with$g`) along the chains ending in such a call, which then call `g$lent`; code without `scope move` gets no copies. It needs conditions in signatures and copies of ordinary routines, not only of lent ones.
  - (c) **Chosen while running.** A closure of a named function carries its `$lent` copy's address too, and a lent copy calls through it; a lambda's closure has none and counts as keeping. No signature changes, one more word per closure.
- **The compiler's sharing needs another shape first** (2026-12-16). Switching the build plan (`native_link`'s `native_object`, `fallback_object`) and `shared_packages` from `arc { … }` to `scope move` builds lent copies that count moved values: `module_plan` and `fallback_plan` return a part's plan holding the plan's own lists (`declarations: plan.declared`), and `keep_new`, `entry_bytes`, `proven_checks`' walks, and core's `enumerate`, `insert` and `split` build lists, sets and pairs from the packages' strings. So compiler tasks build values from the shared parts, and `scope move` needs either `.copy()` of what they keep (most of the plan per part) or a different shape: functions that return views or indexes into the shared value instead of its parts. Until then those sites stay on `arc`.
- **The scoped split** (built, #1761). Several `spawn`s in one `scope` may take the same variable `mut` when the footprints of the functions they call, with their arguments put in, are proven pairwise disjoint (the reads of each, too, are kept off the others' writes: a task may read a part another writes only if that part is in neither's footprint, or the read is in its own). The value is not copied: each task gets the address of the parent's block, and the scope's end joins them. Until the end, the parent can't touch the variable.
- **Counts.** No count in the shared value may change during the scope: two threads would change one plain count. A task writing its part replaces a block only below its footprint, and the blocks above it (the record, the list holding `modules`) are held by the scope, so their counts stay. A part's block replaced by a write is let go by the writing task (its count is that part's alone). Open: a block reachable from two parts (shared by both, e.g. a common `String`) has its count changed by both: forbid writes that let go of a block reachable from outside the part (proven by "held once"), or count such blocks atomically (`arc`, SPEC.md 10.5).
- **Growth.** A write that grows a part may move its block (a `push` past room). That is safe only when the part is a block of its own (a field holding a list, an element that is a block): the move changes only the word in the part. A range of an array's items is not a block: no growth of the array inside the scope, the array's length is fixed for the scope (the footprint excludes `len`).
- **A narrow lock for overlapping writes.** Where two tasks' footprints may overlap (unproven disjointness), the program can declare a lock per part instead of one per value: `type World = { modules: []Mutex[ModuleState] }` today; later a footprint-keyed lock taken only by the tasks whose footprints meet, chosen at compile time from the unproven pairs.
- **Open questions.** Declared versus inferred footprints (inferred from bodies is more convenient and can't be wrong, but a change of body silently changes what callers can run in parallel; declared keeps the promise in the signature; both could coexist, inferred checked against declared). How to state counts of blocks reachable from two parts. Relation to `Owned[T]` (SPEC.md 10.7): a part given to a task is like a temporarily moved `Owned` slice; maybe the split is `Owned` borrowing with footprints as the borrow's extent. Whether reads need footprints too (`reads p.f`) so a task may read what another doesn't write, or reads of written parts are refused outright.

## Standard library

std has `actor`, `fs`, `http`, `io`, `net`, `posix`, `process`, `term` and `time`. Entries for other modules (json, toml, web, ORM) wait for those modules.

### Web pages and apps
Typed attributes (`href` taking a `Url` type instead of `safe_url` at render, `class` from a list); keyed lists in the client's morph; forms read into a typed record with per-field errors; typed route parameters checked against the handler, `*` wildcards, static files; an app and routes in one program; sessions kept through the ORM; Elm-style commands for slow work in `update`, run in tasks; the site's, terminal's and VS Code's highlighters knowing markup. Open: can `view` use capabilities, and whole page or diff per message. (user, 2026-11-20)

### Datastar as the web client (user, 2026-11-30; lab trial 27)
std.web renders typed `Html[Msg]`, but the session loop and its `app.js` left with Rust's `strata serve`, so the client has to be built again. Datastar (data-star.dev) is the same model, run from the server: the page posts events, and the server answers with SSE events that morph HTML into the page by id (`datastar-patch-elements`) or set client values (`datastar-patch-signals`). Its core is one MIT file of about 12.5 KiB, pinned and shipped as `app.js` was. It adds server push (a page updated by a timer, verification results as they arrive) and keyed morphing, which our client lacked.
- Every `data-*` attribute is generated by std.web from `Html[Msg]`: users write no Datastar expressions, `AttrName` still refuses `on…`, and no logic runs in the page.
- The free core only. Datastar Pro's features (`data-persist`, `data-query-string`, `data-replace-url`, view transitions, the inspector) are under a commercial licence that forbids open-source use.
- Each open page holds a connection, which needs green tasks (#725) to scale.
Open: what the generated subset can't express; whether pages stream by default.

### Apps in the browser
A WebAssembly build of a web app, so the same code runs client-side. (user, 2026-11-20)

### UI components with their own state
The Elm architecture keeps one model for the whole app, which grows unwieldy. Components with local state, as in React, SwiftUI, Flutter and Iced: a component is a type with its own state, an `update` from its events, and a `view`; the runtime keeps each component's state at its place in the view tree (by position, or by a key in lists), so its parent never holds it.

```strata
type Button = { label: String }                 // what the parent passes in
type ButtonState = { pressed: Bool }            // private to the module
type ButtonEvent = | Down | Up

impl Component for Button {
  type State = ButtonState
  type Event = ButtonEvent
  fn initial(self) -> ButtonState { ButtonState { pressed: false } }
  fn update(self, state: ButtonState, e: ButtonEvent) -> (ButtonState, Option[Clicked]) {
    match e { Down => ({ pressed: true }, None), Up => ({ pressed: false }, Some(Clicked)) }
  }
  fn view(self, state: ButtonState) -> Html[ButtonEvent] {
    button(color: if state.pressed { dark } else { light }, on_down: Down, on_up: Up, self.label)
  }
}
```

- Encapsulation: the state type isn't public, so a parent sees only what goes in (the props, `Button`) and what comes out (`Clicked`), as an object's private fields and public methods would give.
- State stays a value: `update` returns the new state; the runtime stores it. Nothing is mutated behind the program's back, so updates stay provable (`ensures` on `update`) and replayable.
- When `update` runs: on events, not every frame. A `view` attaches each handler to its component's place in the tree (`on_down: Down`), so the runtime knows which component an event belongs to. Events are queued and handled one at a time on the UI's loop. For each event the runtime:
  1. calls that component's `update` with its stored state;
  2. stores the new state;
  3. if the state changed (equality on immutable values is cheap), calls that component's `view` again, and its children's only where their props changed;
  4. diffs the new tree against the old one and patches the screen.
  An event the component sends out (`Clicked`) is delivered to its parent's `update` the same way. Async work (a request, a timer) is a task that posts an event back when it is done. Per-frame work (a game, an animation) subscribes to a `Tick(dt)` event, which only subscribed components receive. Finer-grained updates later, as in Solid or Svelte: record which state each part of a view reads and change only those nodes, with no diff.
- Nothing global is threaded into components. The runtime owns the event sources, and only it holds capabilities (`run_app(cap screen, cap net, App {})`). A component describes, as data, what it wants:
  - the handlers in its `view`;
  - `subscriptions(self, state) -> List[Sub[Event]]` (`every_frame(Tick)`, `key_down(Pressed)`), read again after each update;
  - commands returned from `update` (`Fetch { url, done: Loaded }`), which the runtime runs with its own capabilities and whose results come back as events.
  So `update` and `view` stay pure: provable, and tested by calling them, with no mocks. A child is placed with `mount(child, on_out: f)`, which maps the child's output events to the parent's events.
- **Types inside an impl.** The sketch uses associated types (`type State = ButtonState` in an `impl`), which contracts don't have. Either the spec adds them (section 6), or the trait takes them as arguments, as operator traits already do (`impl Component[ButtonState, ButtonMessage, Clicked] for Button`). Associated types read better and let `C.Out` be named.
- **Messages.** A component's own message type (Elm's `Msg`) is what its view's handlers send to its own `update`; its `Out` is the message it sends up. Unlike Elm, the parent doesn't wrap and forward its children's messages: the runtime routes each message straight to the instance whose view made it, and only `Out` goes up, through `mount`'s `on_out`.
- **The runtime keeps the whole instance tree.** Each mounted component is an instance (its props, its state, its children); a node of the screen's tree records the path of the instance that rendered it (child indices from the root, or keys in lists) and its handler's index. A click is routed down that path; the target's `update` runs, its `Out` is mapped by the parent's `on_out` and handed to the parent's `update`, and so on up. Typed with no `Any`: an instance is a trait value `Live[P]`, where `P` is its parent's message type.
- **Sending nothing**: a component that never sends anything up has `update` return `None`, the variant type, which is a subtype of every `Option[T]` (variants are types), so it fits the trait's `-> Option[O]` with no `Never`; `mount` then needs no `on_out`. `None` is a value, not `()`: the only value it can send.
- **Props and state are one**: every field is state; a parent's constructor may set any of them, the others take their defaults. When the parent renders again, the fields its constructor writes take the new values and the rest are kept. Which fields a parent may not set is the question of private fields, separate (user, 2026-11-27).
- **State in `self`, changed in place** (user, 2026-11-27; replaces the Elm shape above): a component is a record whose fields have defaults (`type CounterPage = { count: I64 = 0, panel_open: Bool = false }`), so no `initial`. `fn update(mut self, event: E) -> Option[O]` changes the fields in place and maybe sends one event up; `fn view(self) -> Html[E]`. Strata's `mut` has no aliasing, so this keeps Elm's safety (nothing else sees the change) with React's ease. Open: when the parent renders again with new field values, which fields are its props (taken from the new value) and which are state (kept): marked fields, or "fields the parent's constructor wrote are props".
- **I/O in components** (user, 2026-11-27): a component may take capabilities in `update`, so it can fetch without sending a message all the way to the runtime. The trait can't know which ones, so `update` takes one extra argument whose type each component chooses: `fn update(self, cap world: W, state, message)`, with `W` a record of capabilities (`{ net: Net }`, or `{}` for a button). The runtime passes the app's record of capabilities, which must have every field some mounted component asks for (a structural bound, checked at `mount`). Long requests run in a task that posts a message back, so the UI loop never waits.
- **Testing with do-nothing capabilities**: a test's capabilities are do-nothing mocks (SPEC 6.10), so `update` and `view` are tested by calling them.
- Shared state (the signed-in user, a cart): one or two stores passed down as context, each an ordinary state and update, which any component may read and send events to. (user, 2026-11-27)
### `std.http` and `std.net`
Streaming bodies (server-sent events), a client connection pool, `expect: 100-continue`, timeouts beyond a caller's `race`, binary bodies. (Claude, 2026-11-26)

### ORM: relations and keys
Joins and relations (a project's to-dos), a `Key[T]` over several columns, `WeakKey[T]` without `REFERENCES` for history that outlives its row (the user's call, later), and a second model of each key column's values so `verify` can require a delete to leave no reference behind. (user, 2026-11-25)

### Mocks: recording and inline mocks
Recording a mock's calls (open: per value or per type), inline mocks (`mock Db { find(id) => None }`, the rest generated), and std's stand-ins as `pub mock`s. (user, 2026-11-21)

### `std.array`
`exp`, `log` and the trigonometric functions, `concatenate`, masks, `cumsum`, `linspace`, `solve`, and operators once special methods exist. (user, 2026-11-26)

### `std.toml` writer that keeps layout
A writer that keeps comments and layout, so `strata.toml` can be edited in place. (Claude, 2026-11-22)

## Interop

### Foreign objects by handle
Values cross `extern python` and friends as JSON, which is slow for large data. Opaque handles to foreign objects (`extern python type Model`) or a binary path would keep NumPy arrays and models on their side. (user, 2026-11-21)

### More from `derive C for f`
Static libraries, Linux `.so`, `mut` parameters, calls from several host threads, wrappers that check a function's `requires` and answer an error, and a trait giving a file's head once. (user, 2026-11-25)

### `derive Rust for f`
Calling Strata from Rust, the other direction of `extern rust`. (user, 2026-11-25)

### Linking Rust with lld
Built executables with `extern rust` are linked by clang. Linking with lld would need a libSystem stub with what Rust's std calls. (Claude, 2026-11-26)

### A pool of foreign workers
`extern python` and `extern ts` use one worker per program with calls serialized. A pool would let tasks call at once. (Claude, 2026-11-25)

### Scoped `Ref`
`ref (graph, view) { … }`, in the form of `arena` and `frozen`: inside, each name is a `Ref[T]`; at the end each is written back as a plain value, and no handle leaves the block, so cycles and parent links are freed when it ends and `Weak` is rarely needed. Open: requiring a block may be too restrictive, and a library type holding a `Ref` would then need its users to open one. Two ways around that: a contract marking a type as needing such a block, checked where it is used; or `Ref` and `Weak` written freely, with the compiler deciding where back links are weak, which a tree can't always say. (user, 2026-12-04)

## Reference pages for the site from core and std

`strata doc` prints a module's or a definition's docs at a terminal. Left: the same pages written in the site's style, next to the hand-written language docs.

## A pipeline per module (user, 2026-12-10)

Each module goes through every stage (parse, elaborate, lower, count, LLVM text) as soon as the modules it imports are ready, the import graph read from the `use` lines; generics are instantiated when a module asks for them. Modules are parsed apart and number their own ids. Left: elaboration spread over the modules, once task results are moved rather than copied back.

## A REPL and debugger (user, 2026-12-12)

`strata repl` is built on std.term: one live JIT session with core and std loaded once, definitions kept when they check, an expression's value printed under it. Left:
- The look of PureScript's "iris": a header line with key hints, numbered input lines, an entered definition answered by its type (`└ greet :: String -> String`), a completion menu under the cursor, `:`-commands offered as a menu, brackets matched.
- Ctrl-R history search, wide characters and wrapping of long lines.
- Tasks kept between lines, and output shown as it is printed.
- A debugger in the same interface: attach to a running program; at a breakpoint run code, print values, read globals, change code, then continue.
- The same highlighting across the REPL, the debugger, `strata` output and the site.
- Bounds over a record's fields as a `where` read by the checker (user, 2026-12-14): `fn f[T: Record where T.fields.all(f -> f.type_ is MachineScalar)]`, any condition over `T.fields` a bound the body may rely on. `T: Record[C]` (built, SPEC.md 6.6) is its special case and would become sugar for it.
