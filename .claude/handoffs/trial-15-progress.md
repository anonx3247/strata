# Trial 15 (one walker): where it stopped

PR #789 (draft, base lab-typed-tree). Read its body first.

Next: termination onto the stored targets.
1. Factor the typed tree's building out of `main.typed_tree_command` (about 280 lines inline) into a function that gives `List[typed_tree.Module]` for a program.
2. Add `targets: Dict[String, Set[String]]` (label to labels) to `termination.Ctx`. In `analyze_with`, take a node's calls from it when present, else from `calls_within`.
3. Behind `STRATA_TYPED_TREE=--termination`, fill it from `typed_tree_calls.graph_of` (labels must match `impl_label`'s), run termination both ways on std, and count the verdicts that agree. #785: 61 of 68 recursive functions agree; trait default bodies are under the trait's name.
4. When the stored tree is the typed one, delete `calls_within` through `bind_head` (about 450 lines).

Also open: `rewrite` over the typed tree (`map_typed_children`), `rewrite_scoped` for `walk.free_replaced`, and labels on `children` for `tree` and `locate`.

Seed: trial 14's `target/strata` reads the merged core; this worktree's `target/dev/strata` is the current build.
