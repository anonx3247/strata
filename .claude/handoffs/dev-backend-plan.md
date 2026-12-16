# Plan: the dev backend (2026-12-16)

Step 1 of `subsecond-plan-2026-12-16.md`. Dev builds go MIR → abstract assembly (the 12-07 sketch: mutable virtual registers, no SSA, no phi) → linear-scan register allocation → arm64 words → a Mach-O object built in memory, one per part, the parts in parallel. Release builds, `code_generation = "O1"` and the JIT keep LLVM. Today LLVM takes ~10.5 s CPU of a ~36 s cold self-compile; the target is 0.8 s, plus 0.2 s to link.

## 1. What the backend takes in, and what LLVM does with it today

The plug is `write_and_link` (`compiler/backend/module.strata`). It takes the finished program (`finished_program`, then `destinations_placed`, `allocations_under`, `mutexes_placed`), `build_plan` cuts it into parts (`placement_of`, one part per carrier), and `link` (`backend/llvm/link.strata`) runs `part_object` for each part in a task of its own, then links the objects and the runtime object with `linker_command`. The dev backend takes the same `BuildPlan` and `ModulePlan` (one per part) and gives object bytes. `link` keeps its runtime object, its linker command and its renaming. The object cache (`part_key`) can stay: a key from `"dev"` plus the part's digests.

What MIR holds (`backend/mir/module.strata`):

- **Values.** `ValueType` is `Word`, `Wide` (i128), `Aggregate { words }`, `Bit`, `Vector { lane, lanes }` or `Nothing`. Each value is defined once, and **is used only in its own block** (or is a parameter). So values are block-local, and the only things that live across blocks are **slots**. `slots_in_memory` already splits slots into those whose address is taken (`escaped`: they need memory) and the rest. In abstract assembly a value is a virtual register written once in its block, and a slot that does not escape is a virtual register written many times: exactly the sketch's mutable register. No SSA rebuild is needed and there is no phi.
- **Operations.** Constants, `Extend`/`Truncate` (i128), `Assemble`/`ExtractWord`/`InsertWord` (aggregates), `TextAddress`/`IntegerAddress`/`FunctionAddress`, `WordArithmetic` (add, sub, mul, and, or, xor, shifts, signed and unsigned division, and float add, sub, mul, div on the doubles words hold), `Compare` (6 integer, 2 float), `Overflows` (add/sub/mul, signed or not, on words or wide), `FloatRounded` (to f16, bf16, f32 and back), `FloatFunction` (`sqrt`, `floor`, `ceil`), `BitWord`, `OnVectors` (30 vector operators), `Load`/`Store` (`Whole`, `Narrow` 8/16/32 signed or not, `Float32`, `Unaligned`), `Replace`, `PartAddress`, the slot operations, `Same`/`Take`/`Move` (copies: no code), `Unique`, `CallNamed`, `CallAddress`, and the count operations `Dup`, `TakeOut`, `Drop`, `Retain`, `Release`, `DropBy`. Terminators: `Jump`, `Branch`, `ReturnValue`, `ReturnNothing`, `Unreachable`.
- **Landing pads.** `Routine.cleanups` maps a call's value to a `Cleanup` (`dups`, then `drops` of values and of slots). `backend/mir/unwinding.strata` decides which calls get one (`stopping_symbols`, and after #1645 only where a supervised task may run). The builder turns such a call into an `invoke` whose pad stores the exception, runs the dups, then a chain of drops shared between the function's pads (`shared_chain`), then `resume`. The personality is `__gcc_personality_v0`. `main` stores `strata.unwind_stop` into `strata_unwind_stop`. `tasks.c` starts a forced unwind (`_Unwind_ForcedUnwind`) with that stop routine. SPEC 9.2: "the path that doesn't panic runs no added instruction".
- **Text the builder parses rather than builds** (`declarations_text` in `backend/llvm/text.strata`). It holds:
  - the count fast paths `strata.dup`, `strata.take` and `strata.drop` (internal, `noinline`);
  - `strata.poll`, a load of `strata_attention` that calls `strata_attend` when it isn't 0;
  - the memory accesses, defined in the module and always inlined: `strata_load`/`store`/`load_byte`/`store_byte`, `strata_store_zeros` (memset), the atomics (`load`, `store`, `exchange`, `add`, `compare_exchange`, all seq_cst), `strata_hash_mix`, and `strata_heap_now` (`tpidrro_el0`, masked, indexed by `strata_heap_key`);
  - the C crossings (`crossing_lines`): routines that convert words to C scalars and structs by AAPCS64, with struct by value, HFA and struct results.
- **Per module.** `text.N` and `integer.N` constant blocks (a header word of -4294967296, then the length and bytes, or the limbs), private and unnamed_addr. Each defined function is external, with `frame-pointer=non-leaf`. Shared routines are copied in as `available_externally` (for inlining) and are `alwaysinline`. The entry part also gets `main`, `strata.unwind_stop`, `strata.unwound_text` and `strata_program_identity_value`.
- **Polls** are MIR calls of `strata.poll`, written by lowering. **Tail calls** are already loops in MIR (`self_tail_calls_looped`), so LLVM needs no musttail. **`dbg`** statements are ordinary calls. **No debug info** is emitted: no DIBuilder use, no DWARF line tables. Names in traces come from symbols through `dladdr`, which sees only global symbols, and from `backtrace()`, which walks frame pointers (`runtime.c`, `tasks.c`). So the dev backend needs global function symbols and a frame record in every function, and no DWARF.
- **Runtime calls.** Every C function is named in MIR as an extern (`ForeignFunction`) and called with words: no special ABI beyond the crossings.

## 2. Where it plugs in

- `strata build` takes `--backend dev|llvm`. Dev is the default for dev builds once milestone 3 passes. `release`, `optimizes_code` and `--emit-llvm` take LLVM. `strata test`/JIT stays LLVM; see the deferred list.
- `write_and_link` splits on the backend after `build_plan`. With dev, each part goes to `dev_object(part) -> []u8 ! String` in its own task (the same `scope`/`spawn` shape as `part_object`). The bytes are written once to `{output}.part{n}.o`, then `linker_command` runs as today.
- **Fallback, per routine.** `select_routine` gives `Unsupported(reason)` for what it can't do yet (vectors at first). Those routines, plus everything the declarations text defines that the dev backend doesn't, go into one extra **LLVM fallback part**: a `ModulePlan` holding only them, built by today's `module_object`, with `strata.dup`/`take`/`drop`/`poll` given external (hidden) linkage there so the dev parts can call them. This lets every milestone run on real programs before the dev backend covers everything. Each milestone's gate states how many routines may fall back. `--backend dev` prints the count with `--timings`.
- **Mixed builds as a bisection tool.** Since dev and LLVM objects keep one convention and one set of symbols, an environment variable `STRATA_DEV_ROUTINES=<hash prefix>` sends only matching routines to the dev backend (the rest to the fallback part). `tools/dev-bisect.sh` halves the set until a differing example points to one routine.

## 3. Module layout

`compiler/backend/native/`, beside `llvm/` and `mir/`. The target-independent parts are at the top; arm64 and Mach-O are in their own folders, so another target later adds folders and changes nothing above them.

| module | what it is for |
|---|---|
| `native/assembly.strata` | The abstract assembly: types, instructions, routine, well-formedness (`fits`). |
| `native/select.strata` | MIR routine → abstract assembly: instruction selection, slots to registers or frame cells, calls by the convention, landing pads as blocks, inline expansion of the memory accesses, polls and count fast paths. |
| `native/convention.strata` | Where each parameter and result goes for a signature (the AAPCS64 lowering LLVM gives the same IR signature); the C crossings' lowering. |
| `native/liveness.strata` | Live intervals over the linear block order. |
| `native/allocate.strata` | Linear scan: physical register or spill cell for each virtual register, with fixed registers at calls. |
| `native/frame.strata` | Frame layout: frame record, callee-saved pairs, spill cells, escaped slots, outgoing arguments; prologue and epilogue. |
| `native/model.strata` | A model of running abstract assembly (as `mir/model.strata` is for MIR), for the laws. |
| `native/text.strata` | Abstract assembly as text, for `--emit-assembly` and failing laws. |
| `native/arm64/instruction.strata` | arm64 instructions as a type: operands as refinements (`u12 where it < 4096`, register numbers < 32). |
| `native/arm64/encode.strata` | Instruction → 32-bit word, and a decoder for the round-trip law. |
| `native/arm64/emit.strata` | Allocated abstract assembly → arm64 instructions → words, branch fixups, relocations, call-site table. |
| `native/macho/object.strata` | MH_OBJECT writer: `__TEXT,__text`, `__TEXT,__const`, `__DATA,__data`, `__LD,__compact_unwind`, `__TEXT,__gcc_except_tab`, symbol and string tables, relocations, `MH_SUBSECTIONS_VIA_SYMBOLS`. |
| `native/macho/unwind.strata` | Compact unwind encodings and LSDA bytes (section 7). |
| `native/module.strata` | `dev_object(part: ModulePlan) -> []u8 ! String`; the entry part's `main`, `strata.unwind_stop`, the identity value. |

## 4. The IR: types, contracts and laws (spec first)

The first PR is this skeleton: types and signatures with contracts, the laws, and `?hole` bodies, checked with `strata check` until they fit. The holes are filled afterwards, one at a time.

```strata
//! The abstract assembly: routines of blocks of instructions on mutable virtual registers, below MIR and above a target's instructions.

/// A register: virtual (any number, assigned by the allocator), or fixed to a target register by the convention (an argument or result register at a call, entry or return).
pub type Register =
  | Virtual(u32)
  | Fixed(u8)

/// What a register holds: a 64-bit integer word, or (later) a 64-bit float or a 128-bit vector, which take the target's other register file.
pub type RegisterClass =
  | General
  | FloatClass
  | VectorClass

/// How many bytes a load or store moves, and how they are extended to a word.
pub type Width =
  | Bytes8
  | Bytes4 { signed: Bool }
  | Bytes2 { signed: Bool }
  | Bytes1 { signed: Bool }
  | FloatBytes4

/// What a symbol is to the object: defined in this part, or elsewhere (another part, the runtime, libSystem), whose address the linker gives.
pub type Symbol = { pub name: u32, pub local: Bool }

pub type Instruction =
  | Constant { into: Register, value: s64 }
  | Copy { into: Register, from: Register }
  | Arithmetic { into: Register, operator: ArithmeticOperator, left: Register, right: Operand }
  | CompareInto { into: Register, comparison: Comparison, left: Register, right: Operand }
  | OverflowInto { into: Register, operator: OverflowOperator, signed: Bool, left: Register, right: Register }
  | FloatOperation { into: Register, operator: FloatOperator, left: Register, right: Register }
  | Load { into: Register, base: Register, offset: s32, width: Width }
  | Store { from: Register, base: Register, offset: s32, width: Width }
  | Atomic { into: Register, operation: AtomicOperation, address: Register, operands: []Register }
  | AddressOf { into: Register, symbol: Symbol, addend: s32 }
  | CellAddress { into: Register, cell: u32 }
  | ThreadRegister { into: Register }
  | Call { callee: Callee, uses: []Register, defines: []Register, pad: u32? }
  | LandingPad { exception: Register }

pub type End =
  | Jump(u32)
  | BranchIf { condition: Register, then: u32, otherwise: u32 }
  | Return { uses: []Register }
  | Trap

pub type Block = { pub instructions: []Instruction, pub end: End }

/// A routine: its blocks (block 0 first), each virtual register's class, its frame cells (escaped slots, sized and aligned), and the landing-pad blocks.
pub type AssemblyRoutine = {
  pub name:     u32,
  pub blocks:   []Block,
  pub classes:  []RegisterClass,
  pub cells:    []Cell,
  pub exported: Bool,
}

/// Whether a routine fits: every register read is written on every path to the read, every block named exists, every pad named is a `LandingPad` block, fixed registers appear only around calls, entry and returns, and each register is used in its class.
pub fn fits(routine: AssemblyRoutine) -> Bool { ?fits }

/// The abstract assembly of a MIR routine that fits, or why it can't be selected yet.
pub fn select_routine(routine: Routine, signatures: Dict[String, Signature]) -> AssemblyRoutine ! Unsupported
  requires routine_fits(routine)
  ensures it is Ok(selected) => fits(selected)
{ ?select_routine }

/// A register or spill cell for each virtual register.
pub type Allocation = { pub places: []Place, pub saved: []u8, pub spill_cells: u32 }

pub fn allocated(routine: AssemblyRoutine, target: Target) -> Allocation
  requires fits(routine)
  ensures no_two_live_share(routine, it) && callee_saved_respected(routine, it, target)
{ ?allocated }
```

Laws. Each is proven by `verify` where the prover can do it within the 2M rlimit; for the rest the plan says so and the laws fuzzer checks them:

- `selection_keeps_meaning`: for a MIR routine that fits and a world (`mir/model.strata`'s `World`), `run_model` on the routine equals `run_assembly` (`native/model.strata`) on its selection. This is the main law. It is proven by cases on each operation, one lemma per `Operation` constructor (the selection of one instruction keeps its meaning), and checked whole by the fuzzer.
- `no_two_live_share`: two virtual registers whose intervals overlap get different physical registers, or different spill cells. This is the contract of `allocated`, and a separate checker would duplicate it. Proven on the interval sweep.
- `callee_saved_respected`: a register live across a `Call` is in a callee-saved register or a cell. A landing pad then sees only what the unwinder restores.
- `allocation_keeps_meaning`: `run_assembly` of the routine equals the run of its rewrite with physical registers and spill code.
- `encode_round_trip`: `decoded(encoded(i)) == Some(i)` for every arm64 instruction value. The refinements on operands make every value encodable, so no encoder failure exists to test.
- `branch_in_range`: a fixup's offset fits its field (`b.cond`/`cbz` ±1 MiB, `b`/`bl` ±128 MiB). A routine too long for `b.cond` is given an inverted branch over a `b`.
- `compact_unwind_matches_prologue`: the encoding written for a routine names exactly the pairs its prologue stores, at the places frame mode reads them.
- `lsda_covers_pads`: every `Call` with a pad has a call-site entry whose range holds the `bl`, landing at the pad's offset; calls without one are covered by "no action" ranges, as LLVM's tables are.
- `object_well_formed`: section offsets are aligned, relocations are within their section, symbols sorted (locals, then externals, then undefined), string-table offsets in range.

The tests that remain are the ones that touch the outside world: link with `ld`, run, compare output (section 5).

## 5. How correctness is checked

1. **Laws** (section 4), before any program runs.
2. **Mixed linking.** From milestone 1 on, every example links dev parts with LLVM parts. A convention mismatch shows up as soon as one side calls the other. A **convention probe** (`tools/dev-convention-probe.sh`, outside world) compiles one function per signature shape with LLVM (word×n, wide at every register position, aggregates of 2..12 words as parameters and results, vectors, void), calls it from a dev part and the other way, and compares. Where LLVM puts an i128 or an aggregate past eight words, and how it returns more than eight words (sret demotion, and which register carries it), is read from this probe, not assumed.
3. **Differential runs.** `tools/check.sh dev` builds each `examples/run/*` with `--backend dev` and with `--backend llvm` and compares stdout, stderr and exit code with each other and with `expected.txt`. The unwinding examples (`cancel_unwinds_holders`, `core_panic_unwinds` and the supervised ones) are in that set. When one differs, `tools/dev-bisect.sh` finds the routine (section 2).
4. **Bootstrap fixed point with the dev backend.** `tools/bootstrap.sh --backend dev`: the LLVM-built seed builds stage 1 with the dev backend; stage 1 builds stage 2 and stage 2 builds stage 3, both with the dev backend. Stage 2's and stage 3's part objects must be the same bytes, so the emitter must be deterministic (SPEC 8.8). Also, **the dev-built stage 2's `--emit-llvm` text of the compiler must equal the LLVM-built compiler's byte for byte.** A compiler miscompiled by the dev backend almost never produces the same LLVM text for 400k lines of input, so this checks the whole compiler as a program.
5. **The dev-built compiler runs `tools/check.sh check packages examples kernel`**, the parts that don't need the JIT.

## 6. Calling convention, frames, runtime pieces

- **Convention.** It equals LLVM's lowering of the same IR signatures on `arm64-apple-darwin` (default `ccc`), so dev and LLVM objects mix and the runtime's calls work. Words in x0–x7, then the stack. The rest (i128 pairs, aggregates as consecutive registers or all on the stack, vectors in q0–q7, results) is fixed by the probe in section 5 and written in `native/convention.strata` as a table with a law per row.
- **Frame.** Every routine gets a frame record (x29, x30) and keeps x29 as the frame pointer. `backtrace()` and the runtime's count profiling need it, and compact unwind's frame mode needs it. The callee-saved pairs x19–x28 that the allocator used are saved in the order and at the places clang uses for the same set, below the frame record. Then come spill cells, escaped slots (16-byte aligned for wide and vector slots) and outgoing stack arguments. Counted slots are zeroed in the prologue, as the builder's `alloca`s are. Whether large frames need stack probes is checked against what LLVM emits for the same frame size on Darwin; the backend does what LLVM does.
- **Calls.** `bl symbol` with `ARM64_RELOC_BRANCH26`, also to another part or to the runtime: the linker resolves all of them alike. `CallAddress` uses `blr`. The register allocator treats x0–x18 and v0–v7/v16–v31 as clobbered across a call. Registers x16, x17 and x18 are never allocated (veneers, platform).
- **Addresses.** Local constants (`text.N`, `integer.N`): `adrp` + `add` (`PAGE21`/`PAGEOFF12`). External data (`strata_attention`, `strata_heap_key`, `strata_unwind_stop`): `adrp` + `ldr` through the GOT (`GOT_LOAD_PAGE21`/`GOT_LOAD_PAGEOFF12`). Function addresses (`FunctionAddress`, release routines in `Drop`): `adrp` + `add` when local, through the GOT otherwise.
- **Expanded in line** (what LLVM gets from `alwaysinline`):
  - `strata_load` and `strata_store`: `ldr`/`str` with a scaled index.
  - the byte forms: `ldrb`/`strb`.
  - the atomics as seq_cst: `ldar`, `stlr`, `swpal`, `ldaddal`, `casal` (LSE, on every Apple arm64).
  - `strata_hash_mix`: `eor`, `mul`, `lsr`, `eor`, `and`.
  - `strata_heap_now`: `mrs tpidrro_el0`, `and`, the GOT load of the key, `ldr`.
  - `strata_store_zeros`: a call of `bzero`.
  - `strata.poll`: the GOT load and `ldr` of `strata_attention`, then `cbnz` to an out-of-line block that calls `strata_attend`, with the poll's pad, if it has one, on that call.
  - The count fast paths stay calls of `strata.dup`/`take`/`drop`, as LLVM keeps them (`noinline`). The dev backend emits their bodies once per part as internal routines, from abstract assembly.
- **Floats.** Words hold doubles. A float operation moves to d-registers with `fmov`, computes (`fadd`, `fsub`, `fmul`, `fdiv`, `fcmp`, `fsqrt`, `frintm`, `frintp`, `fcvt` to and from s/h), and moves back. That is correct from the first milestone and costs two `fmov`s per operation; a float register class comes later. bf16 rounding is whatever LLVM's `fptrunc` to `bfloat` lowers to on M1 (a compiler-rt call or an integer sequence), copied.
- **Wide (i128).** Two general registers. `adds`/`adc`, `subs`/`sbc`, `mul`/`umulh`/`madd`, shift sequences, compares with `cmp`/`sbcs`. Division calls `__divti3`/`__udivti3`/`__modti3`/`__umodti3`, as LLVM does. The overflow checks use the flags (`adds` + `cset vs`/`cs`; `smulh`/`umulh` for words; the 128-bit multiply's overflow as LLVM's `__muloti4` or its inline sequence, copied).
- **Aggregates.** One virtual register per word. `Assemble`, `ExtractWord` and `InsertWord` become renamings and copies.
- **C crossings.** In the fallback part (LLVM) until milestone 4. Then `convention.strata` lowers `CPassing` by AAPCS64 itself: scalars, HFAs in s/d registers, structs up to 16 bytes in registers, larger ones by a pointer to a copy, and `StructResult` through x8. The probe covers these too.
- **Entry part.** `main` (store `strata.unwind_stop` to `strata_unwind_stop`, call `strata_start`, call the entry, truncate the result), `strata.unwind_stop` (checks `_UA_END_OF_STACK`, bit 16, and calls `strata_panic` with `strata.unwound_text`), and `strata_program_identity_value` in `__DATA,__data`.

## 7. Unwinding tables

`__compact_unwind` is used, not `__eh_frame`. The frame shape is always "frame record plus callee-saved pairs", which compact unwind's frame mode (`UNWIND_ARM64_MODE_FRAME` with the x19–x28 pair bits) describes exactly, so no DWARF CFI is needed. ld64 builds `__unwind_info` from it.

- **One entry per routine**, in `__LD,__compact_unwind` (32 bytes, with `S_ATTR_DEBUG` as clang emits it):
  - function start: an `ARM64_RELOC_UNSIGNED` against the routine's symbol;
  - length;
  - encoding: frame mode, plus a bit for each saved pair;
  - personality: 0, or an `UNSIGNED` reloc against `___gcc_personality_v0` for a routine with pads;
  - LSDA: 0, or an `UNSIGNED` reloc against a local symbol at the routine's table in `__gcc_except_tab`.
- **LSDA per routine with pads**, in LLVM's layout:
  - LPStart omitted (`0xff`), TType omitted (`0xff`), call-site encoding uleb128 (`0x01`);
  - the table's length;
  - one entry per call-site range, each a start offset and length from the routine's start, the pad's offset (0 for none), and action 0 (cleanup).

  Every offset is from the routine's start, so the table needs no relocations. The ranges cover the whole routine in order, and calls without a pad get pad 0, as LLVM writes them.
- **Pads.** The emitter records `(call start, call end, pad offset)` for each `Call` with a `pad` as it emits it. Entering a pad, x0 holds the exception. The allocator has already kept everything the pad reads in callee-saved registers or cells (`callee_saved_respected`), which the unwinder restores. The pad block stores the exception in a cell and runs the dups and the shared drop chain (the same `shared_chain` plan the LLVM builder uses: that logic moves to `mir/` so both backends share it). It ends with `bl __Unwind_Resume` and the exception in x0.
- **Forced unwinds** (`_Unwind_ForcedUnwind` with `strata.unwind_stop`) go through the same personality and tables: nothing beyond the above.
- **Checks.** The `compact_unwind_matches_prologue` and `lsda_covers_pads` laws. The unwinding examples in the differential runs. A probe that panics through one routine of each frame shape (0–5 saved pairs, with and without pads) under `cancel_unwinds_holders`-style counting.

## 8. Speed: how 0.8 s is reached

- One pass over each MIR block for selection. Liveness only for slots, since values are block-local and their intervals end inside the block: a backwards dataflow over the blocks for slots, and a single sweep for values. Then one linear-scan sweep and one emit pass with fixups.
- Dense arrays indexed by `u32`, no strings inside the backend (symbol names interned per part, one string table written at the end). One growing `[]u8` per section. No trees and no per-instruction allocation in the hot loops, following the counts/allocation findings of step 3.
- Parts in parallel exactly as today (one per carrier). The objects are written with one write each.
- Milestone 0 measures MIR instructions per part and per routine, so the budget per instruction is known (0.8 s ÷ MIR instructions in the self-compile, at ~6 cores) before code is written. Timings use small pieces repeated (median, instructions), not full runs.
- **Run time of dev-built programs.** Today's dev build runs `always_on_passes` (mem2reg, instcombine, inlining under a limit) and generates the hot functions (`hot_functions.txt`, 406 lines) and the allocator part at -O1/-O2. The dev backend doesn't inline. So a dev-built compiler may run slower, and the bootstrap's later stages with it. Milestone 3 measures this (instructions of a dev-built compiler's self-compile against an LLVM dev-built one's). If the loss matters, there are two options for the user:
  - (a) the hot functions and the allocator part keep going to LLVM through the fallback part, cached by `part_key`;
  - (b) the dev backend gets cheap wins: count fast paths inline, `cmp`+`b.cond` fused, immediates folded, loads with offsets folded.

## 9. Deferred

- **Optimizations** beyond what selection does locally (immediates, compare-and-branch, offset addressing). No inlining, no CSE, no loop work.
- **SIMD** (`Vector` values, `OnVectors`). Routines with vectors fall back to LLVM until a later milestone adds the vector register class and NEON selection.
- **A float register class.** Floats go through `fmov` until then (correct, slower).
- **The JIT** (`strata test`, `run_llvm_jit`). It stays LLVM. Later, dev objects can go to LLJIT through `added_object`, which takes Mach-O objects with compact unwind.
- **Release builds, `optimizes_code`, `--emit-llvm` and precompiled libraries**: LLVM.
- **Other targets** (x86-64, RISC-V, ELF/DWARF for Linux). The layout keeps them to new `arm64/`-like and `macho/`-like folders.
- **DWARF line tables and debug info.** LLVM emits none today either.
- **Removing LLVM's initialization from dev builds** (`prepare_in_process`, contexts) waits until the fallback part is empty (milestone 4).

## 10. Milestones, each with its gate

0. **Measure and probe.** MIR instruction counts per part and the per-part LLVM time on a cold self-compile; the convention probe's table (section 5) written down. **Gate:** both checked in under `.claude/handoffs/`; the per-instruction budget stated.
1. **Skeleton and hello world.** The spec-first PR (types, contracts, laws, holes; `strata check` clean), then the holes filled for words, slots, calls, branches, loads and stores, constants and the entry part, with everything else falling back. **Gate:** `examples/run/hello` (or the smallest printing example) built with `--backend dev` links with `ld` and prints its expected text. The encoder's round-trip law and `object_well_formed` are verified. The fallback count is printed.
2. **Examples.** Wide, aggregates, floats via `fmov`, overflow, atomics, polls, count operations, landing pads with LSDA and compact unwind, the in-line expansions. **Gate:** every `examples/run/*` passes the differential run (section 5.3) with only vector routines and crossings falling back. The unwinding examples pass. `selection_keeps_meaning` lemmas are verified per operation.
3. **Self-compile.** **Gate:** `tools/bootstrap.sh --backend dev` reaches the fixed point (stage 2 and stage 3 objects the same bytes). The dev-built stage 2's `--emit-llvm` text equals the LLVM-built compiler's. The dev-built compiler passes `tools/check.sh check packages examples kernel`. The dev-built compiler's own run time is measured and the decision in section 8 is put to the user.
4. **Speed and no LLVM in dev builds.** Crossings and the count, poll and memory routines are emitted by the dev backend, so the fallback part is empty for programs without vectors. **Gate:** on a cold self-compile (fresh HOME, two or more runs, instructions and wall at low load), the backend phase takes 0.8 s CPU or less and the link 0.2 s or less. LLVM is not initialized in a dev build without vectors. `--backend dev` becomes the default for dev builds.
5. **Later.** The vector and float register classes, and then dev objects in the JIT. **Gate:** the fallback part is empty for the compiler, std and every example.

## 11. Open questions for the user

- Whether the folder is `backend/native/` or `backend/dev/`. The plan uses `native` because the code is not tied to dev builds.
- Whether, at milestone 3, hot functions should keep going to LLVM (section 8, option a), or whether dev builds accept slower code (option b).
- Whether the sketch's reserved `%arg0…`/`%ret` names are kept as written (the plan has them as `Fixed` registers, which the sketch's semantics give: a call clobbers only those, and the allocator preserves the rest).
