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
