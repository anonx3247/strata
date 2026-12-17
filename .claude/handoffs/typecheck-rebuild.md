# Type checker rebuild: handoff

PR #1840 (draft, branch `typecheck-rebuild`, base `c-compiler`, not to be merged by the agent). Design, options and the feature list are in the PR body.

## Status
- Built: the specification in `compiler/typecheck/` (`type_forms`, `tree_writer`, `module`), mostly holes. `compiler/elaborate` does all the checking.
- Definitions matched against the old checker: not measured yet.
- Order of work: comparison harness, baseline counts, names and interfaces, bodies widened by definitions matched, switch, second stage, measurement.

Read so far: elaborate/{state,module,declare,world,types,settle}, infer.strata lines 1-4800, syntax/{tree,written,program,number,places,flat}, package/loading. 
STILL TO READ: infer 4800-12738, read, patterns, keeping, purity, trivial, constants, value_arguments, builtin_keys; SPEC 5-6 (only skimmed).
Reads are capped ~25K tokens each; read infer in <=1700-line pieces.
Coordinator (2026-12-17): keep final tree form behind a small interface (Flat[T] agent will move Expression; will contact us first); draft PR must say which tree form is written. Others are changing syntax places + task-result copying, and removing repeated lowering passes: expect merges.

## Where the old one repeats work
- open_module twice per module; interface() for all modules 2x (3x with type functions); finish_all 2x if package defines a type function; read_works/index rebuilt each pass.
- each def: slot marker per node -> finish_types settles every slot -> settle walk rewrites tree -> flatten -> size check -> placed_flat_module (hash every node type, rewrite tree again) -> carried/Work copies.
- infer_form WrittenMatch: rest_of_errors(written) is Some => copies whole State, runs matching() as a trial, reruns it (subject+arms checked 2-3x, exponential when nested). `mut a[i]` (MarkedMutable bracket): trial State copy with Index.lend, falls back to Index.at.
- annotation_type elaborates a type into scratch nodes, then rewinds next_node.
- type_parameters rewinds next_node to drop nodes of refused bounds.
- value_parameter: conditions name the parameter's own binder, whose index comes after them: rebound walk.
- package_problems: impl pairs are quadratic over world.impls (dependencies included).
## Order of node numbers (must match)
Postorder; interface first, own node last of interface, then each body in job order. impl jobs: law proofs, then methods. Slots unresolved -> "write the type here: it could not be inferred" once per finish (first slot).
## Ids
open_module draws ids: definitions in order (derived impls placed after their type), then sum members not already named; then interface draws parameters/fields/methods/models/laws in text order.
Derives: with_derived_impls adds WrittenImpl with derives:[contract].
## Public surface used outside elaborate
elaborate_package, unused_members, purity.{pure_functions,callers_of,pure_functions_and_ref_writers,sealed_functions}, world.{...}, read.{read_names,read_module}, builtin_keys, types.{empty_solver,fits_without_change,as_sum,...}, patterns (laws), state.is_snake_case/is_upper_camel. print/ uses world+read+types: its world must survive the switch.
## Progress
Committed+pushed spec compiler/typecheck/{type_forms,tree_writer,module}.strata, draft PR open, body in scratchpad/pr.md (update with gh pr edit --body-file).
check takes ~6 s CPU, up to 2 min waiting for a guard slot: run in background.
NEXT: read infer 4800+, fill type_forms (is_open flags, instantiated), tree_writer, then collected/interface_order, then bodies; oracle harness early.
In-place rewrites to cover: #1824 item_appended_to, #1831 item_matched/taken_match_block, #1841 written_back/fixed_key/next_statement (trial+rerun, state.lending_back). Sample: elaborate_samples/accepted/items_changed_in_place.strata. #1841 merged into branch.
duties sample refused on main (BUGS.md:68) - move aside to run accepted_samples tests. Test cmd: cd compiler; guard.sh 6000 500 ../target/strata test . accepted_samples --integration --core ../core --std ../std --runtime ../runtime/runtime.c -o S/tests

## Baseline of the old checker (target/strata, `SCRATCHPAD/measure.sh COMPILER LABEL`, store off, one carrier)
Instructions, G (phase alone):
| | s200 (7,600 lines) | s800 (30,400 lines) | self-build |
|---|---|---|---|
| parse core+std (first two) | 1.43 | 3.00 (first includes the program's read) | 0.90 |
| core elaborated | 5.56 | 5.56 | 5.61 |
| std parse / elaborated | 0.32 / 3.52 | 0.32 / 3.52 | 0.32 / 3.54 |
| package parse | in the first line | in the first line | 10.48 |
| package elaborated and frozen | 2.26 | 7.81 | 42.08 |
| load, the rest | 0.03 | 0.10 | 0.75 |
| index | 4.01 | 7.98 | 20.75 |
Slope of the package's elaboration 200 -> 800: 243 K instructions per line.

## In-place item changes decided in one check (#1824, #1831, #1841)

Still needed for list items (#1859 handles only fields and `+`, in count, with no elaboration rewrite).
Proposed as one rule by the performance session: a read of `xs[k]` whose value only flows back to `xs[k]` takes the item out with `Index.lend`, if `k` reads only immutable names and literals and nothing between reads `xs` or returns, breaks or continues.
Compared with the old code (elaborate/infer.strata) and the sample `items_changed_in_place.strata`:

- #1841 `mut v := xs[k] … xs[k] = v`: the rule is exactly its condition (`fixed_key`, `reads_or_leaves` between, not counting the write-back). `written_back_elsewhere` and `written_back_after_reading` are its near misses.
- #1831 `xs[k] = match xs[k] { … }`: looser on `k`: any names, `mut` ones too (`plain_key`), since the write's key is read before the arms run. The arms may not name `xs`, return, break or continue, as in the rule.
- #1824 `xs[k] = xs[k] + more`: looser twice: `k` as in #1831, and `more` may read `xs`, because it is bound before the item is taken. Only for a list of lists.

So the rule alone would copy where the old checker lends in the last two. The old conditions are kept, all three read from the written statements before anything is checked (`typecheck/statements.strata` `written_back`, `changes_around`; `typecheck/rewritten.strata` `names_or_leaves`), so nothing is checked twice. A variable can't take a name in scope, so the names alone say what is read.
Possible difference, to be looked for by the comparison: the old test ran on checked nodes.

## Decisions

- Interfaces are read by one walk in two modes (`state.signatures_only`): step 1 notes what each definition stands for (types only, no nodes or problems), step 2 writes the nodes. Ids replay because `next_id` restarts.
- Then bodies, each once (`bodies.strata`, `BodyJob`), in their module's state, nodes numbered as they are made.
- A node whose type is not known yet gets a mark (`Atom{NO_MODULE, type+1}`) and an `OpenNode`; `closing.strata` fills marks at the definition's end, only when there are any. An operator on literals alone is a `DeferredOperator`, its call's target a mark too.
- Predicates are held by place (`Types`), gathered after step 2 (`with_predicates`).
- Trial checks gone: an `except` that leaves errors is decided from the patterns (`arms_for`, `shape_written`); `mut a[i]` by asking for the impl (`takes_operator`); an element's expected type by `operator_result`; a method of a literal by its arguments, checked once before the choice (`literal_methods`).
- Not written calls `unbuilt`, which the comparison counts.
- Leaf rules and messages are carried over from the old code; the form of the passes is not.
- Comparison: `tools/compare_checkers`, `compare check core|std|compiler --core core --std std`. With interfaces alone: core 169 of 1618, std 277 of 619.
