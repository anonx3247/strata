# Compiler allocators: measure and plan (2026-12-16, phase 1)

Task: subsecond plan step 3. (a) Preallocate String and List where the size is known or bounded. (b) Add allocators made for the compiler: arenas per phase or module, a name interner, a bump region per routine. Gate (subsecond plan): blocks allocated ÷5, then lower+count CPU ÷5.

## 1. What was measured today

Tree: origin/main eefb8511b. `s1` is main built by the seed, one stage (13.6 s, warm cache). Output: `/private/tmp/claude-501/s/322773487344/scratchpad/alloc-audit/`.

A cold run of `s1 build compiler`, with a fresh HOME and STRATA_MEMORY=1:

| | value |
|---|---|
| blocks allocated | **370.4 M** (398.5 M on 12-14) |
| peak in blocks / pages held | 670 MB / 11.99 GB of page words over the run |
| live at the end | 12.26 M blocks (455 MB): the teardown that 12-14 #6 would skip |
| wall / user | 12.6 s / 46.8 s |

The runtime has no per-site or per-phase allocation counter. STRATA_ALLOCATIONS is dead, and STRATA_COUNTS needs `tools/count-operations.sh` (rewritten LLVM text, sampled per routine, dups and drops only). **A fresh per-site ranking needs a counter build**: the 12-14 method (alloc-deep-2026-12-14.md §0). Its scripts are gone from the scratchpad, so they must be rewritten. It takes ~25 min, ~2 GB of disk (16 GB free now) and one ~8 min counted run. `s1.ll` (194 MB) is already written for it. **Not done: waiting for a go.**

## 1b. Counted run (2026-12-16, measured)

Counter build: `s1.ll` rewritten by `alloc-audit/tools/instrument.py`, which puts an atomic counter on every `strata_allocate*` call (calls and words), every `strata.dup`/`strata.drop` call, and every call into `core:`/`strata$` helpers. The parts are compiled with Homebrew clang -O1 (19 s at -P4). The binary links with runtime.c, an `aux.c` that writes the counters at exit, libLLVM and clang_rt. The cold run takes 422 s. The run allocated 370.4 M blocks, the same as the uncounted run, so the counters don't change the work. Of these, 355.7 M are at compiled sites; the rest are the C runtime's. 288.9 M are charged to a compiler function: a helper's allocations go to its callers in proportion to their calls. The 67 M not charged are helpers reached only through function values. Counted calls: 841 M dups and 1705 M drops (calls, blocks or not). Report: `alloc-audit/report1.txt` (`tools/report.py cnt/sites.tsv run1.bin`).

Phase means the compiler module group the charged function is in. `mir` is backend.mir outside count, and it is mostly the builder that lower calls.

| group | M blocks | MB | M dup+drop calls in own code |
|---|---|---|---|
| mir (builder, used by lower) | 64.2 | 1765 | 243 |
| parse (syntax, lex, parse, walk) | 48.4 | 1296 | 186 |
| stored (index, types, layout) | 43.0 | 1480 | 168 |
| elaborate | 38.4 | 1065 | 282 |
| count | 34.8 | 827 | 136 |
| lower | 27.7 | 957 | 278 |
| llvm | 24.9 | 785 | 73 |
| bytes (store codec) | 5.9 | 634 | 15 |

### Causes, ranked (blocks)
1. **`Some` boxes made by `get`: ~57 M (15%).** `List.get` boxes `Some(item)` when the item is not a plain word. `core:collections.get#278<core:types#10>` alone makes 30.1 M; types#10 is probably `Bool` (not confirmed). Its callers are `IndexSet.contains` (`self.present.get(i) or false`: 16.3 M through `contains<mir#4/#6>`) and `Dict[_, Bool].get` (15.3 M: count's `holds_now`/`followed`, 6.0 M + 5.8 M). Next come `get<mir#12>` 9.3 M (`slot_kind`, `value_kind`), `get<stored.index#2>` 7.7 M (`entry_of`), `get<…held_words>` 3.1 M, `get<world#6>` 2.3 M and `get<numbers#1>` 1.6 M.
2. **List buffers: 57 M.** `allocate_beside` (growth) 12.7 M; `copied` of a list not held once ~20 M (walk 5.4 M, `p` 9.3 M, …); the rest is `list_with_room`.
3. **Texts: 19.7 M.** `joined_pair` (`+`) 5.0 M, `join` 4.2 M, `part` 3.9 M, `c_string_argument` 3.3 M (LLVM C API names). Among the sites, `module_text` makes 4.6 M (path + `join`) and `put_text` 1.5 M.
4. **Records and variants made in compiler code**, by site:
   - mir and count: `builder.emit` 10.4 M, `builder.finish` 6.3 M, `mir.successors` 3.8 M, `count.counted_from` 4.4 M, `hand_offs` 4.2 M, `gives_on_every_path` 3.0 M;
   - stored: `identity_of` 6.5 M;
   - parse: `walk.node` 5.8 M, walk's `held`/`map_*`/`push_*children` ~14 M, `lex.scan` 4.6 M;
   - elaborate: `settle_node` 5.4 M, `without_left_out` 4.3 M.
5. **Byte writers: 4.2 M.** `write_unsigned` makes an `unsigned_bytes` list per number ≥ 128 (541 MB).
6. **Empty dicts and sets: 6 M.** `dict<numbers#5, tree#38>` 3.0 M (`put_type`'s throwaway `types`), `set<…>` 2.7 M.

Dups and drops: `small_int` 84 M dups and `int_power` 43 M drops + 23 M dups come from Int arithmetic on the compiler's paths. `concrete` 38.6 M drops, `unrefined` 32.6 M dups, `push` 28 M dups, `substituted_in` 21.5 M dups.

### What this changes in the plan
- **The largest item is not preallocation but `Some` boxes (15%).** The core fix is `IndexSet.contains` without `get`: `i < present.len() && present.at(i)`, a two-line change. The compiler-side fix is a `Set` instead of a `Dict[_, Bool]`, and `contains`/`at` instead of `get … or false`. The representation fix, a `Some` of a sum held unboxed, is core (§6.3).
- Preallocation (list growth via `allocate_beside`) is ≤ 12.7 M, so ≤ 3.4%, as estimated.
- The interner is justified for module paths: `module_text`/`path_text` make 4.6 M+ texts, and dict lookups on texts are the largest dup site. Routine names are a smaller share.

### PR 1 (steps 2–4), measured targets
1. In count: `Dict[SlotIndex, Bool]` `held` becomes `Set[SlotIndex]`, and every `get(...) or false` over Bool values becomes `contains`. Target ≈ −12 M.
2. `module_text` / `path_text` interned once per module (Index keeps a module's text), not rebuilt per call. Target ≈ −4.6 M.
3. `put_type` encodes a type into a reused buffer, with no throwaway writer or dict. Target ≈ −4 M.
4. `write_unsigned` pushes the bytes in place, with no `unsigned_bytes` list. Target ≈ −4 M and −0.5 GB.
5. Exact push loops in mir/count/lower/elaborate become `list_with_room`/`.map`. Target ≈ −3 to −6 M.
6. `walk.node`/`children`: visitors that don't build a children list, where the callers only iterate. To be scoped.

Expected: −25 to −30 M blocks (7–8%) compiler-side. Core's `IndexSet.contains` (§6.6) is another −16 M.

## 2. What changed since the 12-14 per-site ranking

Several of its top sites are fixed on main, so its ranking is stale:
- `empty_list` is now `value_of(0)`, with no block. This was 64.9 M on 12-14, and it accounts for most of the 28 M drop.
- `core_key` is a dict lookup now. It used to build `"core:" + …` text (6.8 M).
- `concrete` no longer builds `Expression{SelfType}` per call (11.9 M).

Still present by reading (counts are 12-14's and need re-measuring):
- `put_type` still builds a throwaway `TreeWriter { out: [], types: Dict {} }` per type (6.6 M).
- `walk.children` still makes a list per visit (8.1 M; empty lists are free now, so the count is lower).
- `path_text` still uses `+` and `join` (2.7 M texts).
- Not checked by reading, so they may or may not still be there: pushes that copy because the list is not held once (23.5 M blocks, 4.2 GB), builder.emit (9 M), the count tables (hand_offs, without_copies: ~12 M), and `Some` of a counted payload (~10 M).

## 3. Static audit of compiler/ (163.6 k lines)

- **Push loops**: 856 places where `mut xs = []` is followed by a `for` that pushes onto it (script: `alloc-audit/scan.py`, list: `alloc-audit/push-loops.txt`). In 404 of them the push is unconditional and once per item, so the size is exactly the source's `len()`. Hot files: lower/module 44, elaborate/infer 42, elaborate declare/world/module/types/read ~60.
  - Fix: `.map` (which already uses `list_with_room`), or `list_with_room(room: src.len())` when the body does more than map.
  - Saving: only the regrowths. Most compiler lists hold 1–8 items: 1–3 grows each, and 0 when the list has one item. `grown` was 6.0 M blocks (1.6%) on 12-14. **Expected cut: 2–4% of blocks.** It is mechanical and certain, and a small model can do it file by file.
- **Text**: 812 `+` concatenations, only 2 uses of TextBuilder (llvm/text), 0 uses of `join` with a builder. Most are in printing and commands (cold). The hot ones are `path_text`, lower/module's routine names (41), backend/module (42), store (37), and codec put_text.
  - Fix: TextBuilder, or one `concat([...])` that sizes the result once.
  - **Expected cut: ~1–2% of blocks** (texts were 15.7 M on 12-14, 4%).
- **Bounded sizes besides loops**: the MIR builder's instruction list per block, `value_kinds` (known after lowering), the count tables per routine (the value count is known: `IndexSet`/`IndexDict` with room for `routine.value_kinds.len()`), and byte writers in the store codec (size of a node known before writing).
- **No allocator use**: no `arena`, `pool`, `a { … }` or interner in compiler/. Routine names, keys and module paths are `String`, with 200+ `Dict[String, …]` maps (count.strata 34; Routine.name is a String key into `results`, `parts` and `keeping`).

**Conclusion for (a)**: preallocation and text building are certain, small wins, ~4–6% of blocks together. They cannot reach ÷5. The bulk is many small records, variant boxes, `Some` boxes and per-node lists that die with their phase. That is (b)'s job, and representation work (12-14 §6 items 1–5).

## 4. Allocators to add

Each is a value of core's `Allocator` contract (core/allocator.strata), used through `a { … }` blocks and destinations (#1346, #1361). Compiler-side allocators live in `compiler/` (e.g. `compiler/memory/`). Core changes are only proposed (§6).

### A1. Arena per lowered function (lower, `lower_form` → one Routine)
- Shape: one frozen input (the Index), one result (a Routine). On 12-14, 196 M allocations, all dead at the routine's end except the routine. Lower is 11.2 s of 36 s CPU.
- Contract: `arena { lower_form(…) }`. The result is built in the outer heap by destinations, nothing inside is counted, and the arena closes with `live() == 0` (Arena.close's requires). Law: lowering under the arena gives the same Routine as without it (placement changes nothing; SPEC 10.3).
- Blocker to check first: `strata advise compiler --json | grep arena` must show no copies. 12-14 reported "read from an input" and "result of a call through a function value". The count arena trial cost +19% because lists with two holders were copied. Fix the copy reasons it names before adopting.
- Expected: lower's allocations become bump allocations with no counts (dups/drops inside are 0). Lower+count is ~59% memory and counting, so perhaps **−40% of lower's CPU**. Allocation count is unchanged, but each costs a bump instead of a counted page block.

### A2. Arena per counted routine (count, `counted_at` / `prepared`)
- The same shape: Routine in, Routine out; the tables die at the end.
- Contract as A1. The trial cost +19% (allocators-handoff.md), so it goes **after** A1 has shown the copy reasons fixed. The count tables also get room up front (§3), so they never grow inside the arena.

### A3. Per-module arena for elaborate's scratch (elaborate, per definition)
- The solver's substitutions, `bindings_of`, `same_type` scrutinees and settle's lists die per definition. The settled definition goes out by destinations.
- Contract as A1, per definition, not per module: a module's World lives across definitions.

### A4. Name interner (`compiler/memory/names.strata`)
- `type Name = { id: u32 }`, `Names = { by_text: Dict[String, u32], texts: []String }`.
- Contract: `intern(mut self, text) -> Name ensures self.text(it) == text`. Laws: `intern(a) == intern(b) <=> a == b`; interning a name already held does not change `self`.
- Where: routine names and keys in lower/mir (`Dict[String, Kind/Routine/[]CountedWord/Set]` → `IndexDict[Name, …]`), module paths (`path_text` goes away), and later syntax names.
- Frozen after parse+declare, so the parallel phases read it with no counts (frozen blocks are never counted).
- Expected: the text `+` and dict-of-text traffic in mir/count and lower (get<text> was 48 M dups on 12-14, the largest dup site): a few % of blocks, **much of the dup/drop count**.

### A5. Bump region per parse (lex+parse per module)
- Tokens die after parsing. Only the tree survives, and it is built by destinations in the outer heap.
- Contract as A1: `arena { parse(module_text) }`. Lex scan was 3.9 M on 12-14.

### Not proposed
- A new pool: the compiler has no long-lived churned structure that wants one.
- `arc` for the Index: it is already frozen.

## 5. Order and expected block cut

| step | what | blocks (est., re-measure each) | counting |
|---|---|---|---|
| 0 | counter build (needs go) | gives the real ranking | |
| 1 | preallocation: 404 exact push loops, bounded tables, hot text (+ → builder/concat) | −4 to −6% | small |
| 2 | interner A4 | −3 to −5% | −10%+ dups (get<text>) |
| 3 | throwaway removals still on main: put_type writer, walk.children, path_text | −3 to −4% | |
| 4 | A1 arena per lowered function | blocks become uncounted (lower ~50% of blocks) | lower's counts → ~0 |
| 5 | A5 parse arena, A3 elaborate per definition | as A1 for those phases | |
| 6 | A2 count arena (after A1's copy reasons are fixed) | | count's counts → ~0 |

Steps 1–3 cut ~10–15% of blocks. ÷5 on **counted** blocks needs the arenas (4–6). Measured "blocks allocated" in STRATA_MEMORY counts arena blocks too, so for the gate, also count arena bump allocations apart from counted heap blocks. The ÷5 of *blocks* itself needs core representation work (§6).

## 6. Core changes proposed to "alloc" (not to be edited here)

1. **A tally of arena bump allocations apart from heap blocks** in STRATA_MEMORY, so the gate can be read.
2. **A per-site allocation counter that works again** (STRATA_ALLOCATIONS is dead: core has no caller address). For example, `strata build --count-allocations` makes each allocation site pass its id, through core's allocate, into a table that is written at exit. This would replace the out-of-tree LLVM rewrite.
3. **`Some` of a counted payload unboxed** (12-14 item 5), and **tuple scrutinees in registers** (item 3's same_type). Both are lowering changes; they are listed for whoever owns representation.
4. **`list_with_room` / `text_with_room` placed by the running allocator** (sticky placement, #1360), so preallocated lists inside an arena are bump-allocated.
5. **Arena reset reuse** (`heap_reset`, which exists): one arena per carrier reset between routines, rather than one started and ended per routine. A1, A2 and A5 depend on its cost.
6. **`IndexSet.contains` without `get`** (`position < present.len() && present.at(position)`): −16 M blocks (4.4%). It is the largest single core item, and it needs a full bootstrap.
