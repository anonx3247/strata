# Audit: compiler-next/laws and examples/laws

Paths are relative to /Users/neosapien/dev/strata-audit/next. Read-only audit; nothing was run.

## 1. False, vacuous or weakened laws

### H1. `proven_is_true` and `proven_holds` are false as stated: no hypothesis ties the verdict to these packages
- high, CONFIRMED (from the statement; the model functions are holes)
- compiler-next/laws/run.strata:185-203
- Defect: the only hypothesis is `entry.kind == CachedProven`. A `CachedVerdict` is a plain record that anyone can build. Nothing says the prover produced the entry for an obligation of `packages`.
- Scenario: build a `CachedVerdict { kind: CachedProven, ... }` naming the obligation `1 == 2` (or an entry from another package's cache). `condition_holds(run_on(packages, input), entry)` is false, so the law fails. `proven_if_it_ends_is_true` has the same gap.
- Fix: add `requires entry == prover_verdict(packages, obligation)` (or `cache_of(packages).contains(entry)`), so the law states soundness of the prover rather than of any record.

### H2. `pure_is_deterministic` is vacuous
- high, CONFIRMED
- compiler-next/laws/run.strata:84-90
- Defect: `call(packages, function, arguments)` is a mathematical function of its inputs, so `first == second` implies equal results by substitution, whatever `pure_functions` says. The law holds even if `pure_functions` returns every function, including ones that read the clock.
- Fix: index the call by a run or world state, `call_in(run, ...)`, and state that two runs give the same result: `call_in(run_a, f, args) == call_in(run_b, f, args)`.

### H3. `values_never_change` is false for a binder evaluated more than once
- high, PLAUSIBLE (the model is still holes)
- compiler-next/laws/run.strata:109-116
- Defect: `value_when(run, definition, binder, moment)` names the variable by its binder index only. A non-`mut` binder inside a loop body, or in a recursive function, is bound again on each iteration or call.
- Scenario: `for x in [1, 2] { y := x }`. At moments in iterations 1 and 2, `y` holds 1 and then 2, and the law requires them to be equal.
- Fix: quantify over one binding (one activation or iteration instance): `value_when(run, binding, at) == value_when(run, binding, later)` for `binding: Binding` a single dynamic binding.

### H4. `print_injective` is false: the package name is not printed
- medium, CONFIRMED
- compiler-next/laws/round_trip.strata:118-130
- Defect: `Package` is `{ name, modules }` (syntax/program.strata:20). `printed_texts` and `same_names_same_ids` look only at the modules, but the law concludes `stored == other`.
- Scenario: two `WrittenPackage`s with the same module texts and different `name`s elaborate to packages whose names differ and whose printed texts are equal.
- Fix: conclude `stored.modules == other.modules`, or add `written.name == other_written.name` (SPEC states the law per Module).

### H5. `names_outside_hashes` is vacuous, and so is the first conjunct of `rename_changes_one_text_hash`
- medium, CONFIRMED
- compiler-next/laws/binary.strata:121-130 and 142-176
- Defect: `Module { ...module, names }.definitions` is `module.definitions` by record update, so both sides apply `module_hashes`/`entry_hashes` to identical arguments. The law cannot fail whatever the hash functions do.
- Fix: state the law over something that receives the whole module, such as the encoded file's hashes: `stored_hashes(encode(renamed)) == stored_hashes(encode(original))`, or `code_hash` of each definition after a rename through the module (the SPEC form `code_hash(rename(m, id, name), d)`, with `rename` acting on the module).

### H6. Every hash law is satisfied by a constant hash: no sensitivity law
- high, CONFIRMED (missing direction)
- compiler-next/laws/binary.strata:80-176
- Defect: `hashes_are_local`, `bodies_outside_interface`, `names_outside_hashes` and `rename_changes_one_text_hash` state only invariance. `hash = 0` passes all of them, and `rename_changes_one_text_hash` only allows the declaring definition's text hash to change (`== ... || declares`); it never requires the change.
- Fix: add sensitivity laws modulo an injective-hash axiom on `hash_of`: different bodies give different code hashes; different interfaces give different interface hashes; renaming a declared id to a new name changes the declarer's text hash.

### H7. `decode_encode` and `encode_decode` are vacuous if the encoder or decoder always refuses
- medium, CONFIRMED (missing totality)
- compiler-next/laws/binary.strata:51-68
- Defect: each has an `Err(_) => true` arm, and no law says that a stored (elaborated) module encodes. An `encode_module` that always returns `Err` satisfies every 4.11 law.
- Fix: add `law stored_modules_encode`: `elaborate_package(written, deps) == Ok(stored)` implies that `encode_module` of each module is `Ok`.

### M1. `decode_total` is a tautology
- medium, CONFIRMED (it copies SPEC 4.11 literally)
- compiler-next/laws/binary.strata:202-205
- Defect: `x is Ok(_) || x is Err(_)` holds for every value of a Result type. What totality means here is that the decoder ends and never faults, and the law does not state that.
- Fix: delete it and rely on `decode_file` being checked as total (termination plus no partial operations), or state a real property: every byte string either decodes to a module whose `encode` gives the same bytes, or is refused.

### M2. The laws in run.strata and foreign.strata quantify over every `Definition`, not stored ones
- medium, CONFIRMED
- run.strata:41-176; foreign.strata:42-66
- Defect: `values_have_their_types`, `narrowing_holds`, `floats_stay_finite`, `in_place`, `handles_are_capabilities` and `cstrings_hold_no_nul` take an arbitrary `Definition`. Only an elaborated, checked definition satisfies them.
- Scenario: an ill-typed hand-built `Definition` whose node `type_` says `Bool` while it evaluates to an Int breaks `values_have_their_types`.
- Fix: add the `stores(written, dependencies, stored, member, definition)` hypothesis that module.strata uses.

### M3. `released_once` fails for objects the run never created
- medium, CONFIRMED
- run.strata:244-246
- Defect: `object` ranges over every `ForeignObject` number. An object the run never made has `releases == 0`.
- Fix: `requires run_ended(run) && created(run, object)`.

### M4. `shared_fields_one_id` cannot catch the bug it is named for
- medium, CONFIRMED (the SPEC sketch has the same gap)
- module.strata:400-416 (with `shared_field` at 375)
- Defect: "shared" is defined as "the same id in two members or more". If elaboration gives the field `id` of `| A | B with { id }` different ids in A and B, no id is in two members, so the hypothesis is false and the law holds.
- Fix: define shared by name and `with`: for each field name that appears in every member (or in the `with` clause), all members carry it under one id.

### M5. `ids_unique` and the `violations` check deduplicate field ids per definition, which hides duplicate ids inside one record
- medium, CONFIRMED
- module.strata:107-135 (`declarations`) and 1076-1133 (`id_problems`)
- Defect: `fields_here` skips any field id already seen in the definition, so that shared fields count once. A record `{ a, b }` stored with `a.id == b.id` is also skipped.
- Fix: dedupe only across the members of one sum (a field already seen in a sibling member at the same position), or compare whole declarations by (id, name).

### M6. The two enumerations of declared ids disagree, so `stored_keeps_laws` checks less than `ids_unique` and `every_id_named` state
- medium, CONFIRMED
- module.strata:1076-1133 against storage/nodes.strata:53-77
- Defect: the laws use `declarations` (built on `declared_ids`, which includes contract model ids). `id_problems` keeps its own list, which leaves model ids out, and applies the `< 2147483648` filter only to parameters and fields.
- Fix: one function. `id_problems` should iterate `declarations(module)`.

### M7. The `binder_in_scope` check is much weaker than its name
- medium, CONFIRMED
- module.strata:1188-1208
- Defect: it checks only that the binder exists, binds something, and has a lower index. A use in a sibling branch (`if c { x := 1 } else { x }` stored pointing at the other branch's binder) passes. The real law (line 684) is over the hole `in_scope`, so nothing checks scope.
- Fix: implement `in_scope` (the binder's region from `parents`) and use it in the check.

### L1. `stable_from_round_trip` is trivial
- low, CONFIRMED
- round_trip.strata:236-250
- Defect: from `read_back == Ok(stored)` and `read_back == Ok(again)` it follows that `again == stored`, and the conclusion follows by substitution. It does not use `stored_round_trip`; it restates the hypothesis.
- Fix: state it as a lemma with `stored_round_trip` as its proof, or delete it.

### L2. `rename_changes_one_text_hash`: different id thresholds
- low, PLAUSIBLE
- storage/hashes.strata:165 against laws/module.strata:118
- Defect: `text_hash` names ids below 2^32 (`id < 4294967296`), while the laws treat ids at or above 2^31 as derived. Renaming a derived id changes the text hash of a definition that `declares` would accept.

### L3. `arguments_in_order` with positional parameters
- low, PLAUSIBLE
- module.strata:1061-1067 (`parameter_ids`: `parameter.id or 1`)
- Defect: parameters without an id all map to id 1. Two of them make `place_of` return 0 twice, so the check reports a false `arguments_in_order` violation; or an argument's key id is absent and gets -1. The law form (line 311) inherits this through `known_of`.

## 2. Missing laws (most valuable first)
1. Hash sensitivity (H6), and encode totality for stored modules (H7).
2. Elaborate is deterministic and independent of module order: `elaborate_package(written) == elaborate_package(permuted(written))`.
3. `elaborate_package` refuses only with at least one problem: `Err(problems) => problems.len() > 0`; the same for lex and parse.
4. `nodes` and `parents` agree: `parents(d).get(i) == Some(p)` implies the node at `i` is among `children(nodes(d)[p])`, or the definition's body (round trip between numbering and tree shape). `indices_dense` (module.strata:104) is nearly tautological: `nodes` is built by the same walk that `size` counts.
5. Merge (`merge-file`) laws: merging with an unchanged base is the identity, and the merge is commutative where there is no conflict.
6. Printing totality and `printed_text_is_read` under `core` (SPEC says lexing holds for every view; parsing under `core` is unstated either way).
7. The `chosen_sugar` and `reads_as_node` holes (round_trip.strata:132-170) leave `sugar_choice`, which `stored_round_trip` is proven from, unstated in practice.

## 3. Code bugs in the laws modules
- low, CONFIRMED: print_round_trip.strata:186. The doc says "A text's first 600 bytes"; the code clips at 900.
- low, PLAUSIBLE: print_round_trip.strata:49. `only_read` drops any failure line containing "does not elaborate". A "printed text is refused" line whose problem message contains that phrase would be swallowed too. Filter on a typed result instead of on text.
- low, PLAUSIBLE: elaborate.strata:409. `sample_types` falls back to `IntegerType { key: _keys.bool }` when core's 64-bit integer is missing, so the subtyping test then runs on Bool twice without failing. Assert the key is found instead.
- low, PLAUSIBLE: module.strata:1311-1318 (`type_problem`). Any type expression that is an `Atom` is reported as "a slot is left". Check that atom types (`x: None`-like) are never stored as `Atom` expressions, or narrow the check.

## 4. Rule breaches (CLAUDE.md, memory: laws stated succinctly)
- medium: module.strata:50 `stored_keeps_laws` is one law over `violations` (970-1075), `definition_problems` and `id_problems`. These are checker functions that return failure strings and duplicate the individual `holds` laws above them, with different (weaker) content (M6, M7). Drop them and run the stated laws.
- medium: elaborate.strata:349 `walk_failures`, print_round_trip.strata:77 `round_trip_failures`, and elaborate.strata:62/155/228/280 `*_failures` are the same pattern. `map_identity`, `map_children_maps` and `children_smaller` should be `holds` laws on `Node` (walk.strata already has the `Child` contract law style); the round trip is already stated in round_trip.strata, so the integration tests should instantiate those laws.
- low: `declarations`/`id_problems` and `follows_convention`/`is_public` each re-walk `nodes` with their own declared-id logic. Use one generic declared-ids helper (`storage.nodes.declared_ids`).
- low: comments that state facts about code, for example module.strata:265-266 ("which is how a type inference did not find is written"), elaborate.strata:376 ("It keeps each node's kind", which a test then checks), and run.strata:1 ("each function of the model is a hole, which `holes` lists"). They should be contracts or removed.
- low: next/examples/laws/*.st. Memory says next/ sources are `.strata` text with no `.st` examples; the whole of next/examples uses `.st`. Several example laws take an unused dummy parameter (`_a: Int` in decisions.st:11, 27, 48, 76, 138, 150), which looks like a workaround for zero-parameter laws, though `double_of_zero()` in main.st shows a zero-parameter law is accepted.
- low: abbreviations are few; `failures`/`refused` names are fine. `old_` in binary.strata:209 is a keyword escape, which is allowed.
