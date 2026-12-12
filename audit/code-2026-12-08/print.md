# Audit: compiler-next/print/ (read-only, nothing run)

## 1. MEDIUM, CONFIRMED by reading: raw string with U+FEFF does not lex back
- compiler-next/print/expressions.strata:1206 (`can_be_raw`), used by `string_form` at :1196
- Defect: `can_be_raw` checks bytes only (`"`, <32, 127). It does not refuse U+FEFF. The plain path escapes it (tokens.strata:258, `code == 65279` -> `\u{feff}`), but the raw path writes it as is. The lexer refuses a BOM anywhere but the start (syntax/lex.strata:416, "a byte order mark not at the start").
- Scenario: string value `\` followed by U+FEFF (`"\\\u{feff}"`). Printed `r"\<BOM>"`; reading the printed module fails.
- Fix: in `can_be_raw`, decode code points and return false for any code `render_character` would escape (`is_control(code) || code == 65279`). Better: one shared predicate "needs an escape" used by both `render_character` and `can_be_raw`, so they cannot drift.

## 2. MEDIUM, PLAUSIBLE: core names written bare even when the module shadows them
- compiler-next/print/settings.strata:673-677 (`written_name`)
- Defect: `key.module.package == "core"` returns the bare name with no check for a definition or import of the same name in the module printed. The project rule (core names are implicit and bare; a module that shadows one writes core's with its module, e.g. `task.Task`) is not applied. There is no "shadow" logic anywhere in print/.
- Scenario: module defines `type Task = ...` and also uses core's `Task`. Both print as `Task`, so after a reparse they resolve to the local one: a different tree, or a type error.
- Fix: when `name` is also a name defined in or imported by name into `site.module`, write core's as `<last module part>.name` (and check the module path reaches it). Add a law: `written_name` resolves back to `key` under the module's scope.

## 3. MEDIUM, CONFIRMED: no print-then-parse law over trees
- compiler-next/print/ (module.strata, expressions.strata, tests.strata)
- Defect: the token level has laws (tokens.strata:502 `strings_round_trip`, :507 `numbers_round_trip`; `renders_back`). For trees there are only the two operand laws (expressions.strata:247 `looser_operand_is_parenthesized`, :4578 `tighter_operand_is_bare`). They restate the code's own `operand` choice and do not say that the printed text parses back to the same tree. The round trip is checked only by example tests (tests.strata uses `parse_module` on fixed texts).
- Scenario: bugs 1 and 2 above (and any precedence or head-brace case) pass every stated law.
- Fix: state `law module_round_trip(m: Module) requires well_formed(m) holds parse_module(lex(print(m))) == Ok(m)` modulo positions/comments, and the same per expression with a `Place`. Per the laws-stated-not-proven rule, stating it is enough at this level.

## 4. LOW, CONFIRMED: dead or constant branch in `opens_with_brace`
- compiler-next/print/expressions.strata:4568-4571
- Defect: `Compared { .. } => match written.form { Block { .. } => false, _ => false }` always gives false. Either it is meant to look at the first operand, which is a real head-brace risk: `if Point { x: 1 } == p { ... }`. Or it is dead code that reads as a check. Head safety for compared operands seems to come from `of_operand(place)` keeping `head` (PLAUSIBLE, not traced in full).
- Fix: replace with `Compared { .. } => false`, or recurse on the first operand's reading. A law for head places ("a printed head contains no `{` at depth 0 before its block") would settle it.

## 5. LOW, PLAUSIBLE: invalid UTF-8 bytes dropped without notice
- compiler-next/print/tokens.strata:228-230 (`render_text`, `None => position += 1`)
- Defect: bytes that do not decode are skipped, so the output differs from the value. `strings_round_trip` holds only if `String` always holds valid UTF-8. If that is a type invariant, nothing is wrong. If not (for example strings built from bytes), the law is false.
- Fix: rely on a stated `String` invariant (valid UTF-8) and drop the branch, or require it in the law.

## 6. LOW, CONFIRMED: rule breaches (CLAUDE.md)
- expressions.strata:211-212: end-of-line field comments (`// between a keyword and its block: ...`, `// a place that holds a type`) explain what a field is. Rename the field (e.g. `before_block`) or make it a doc comment.
- expressions.strata:3302 area: an inline comment explains behaviour ("read so has the type `x` holds ..."). This states a fact about the code; make it a contract or drop it.
- tokens.strata:268 `hexadecimal` and :440 `integer_text` are the same digit loop with base 16 and base 10 (low_first, then reversed). Make them one `digits_in_base(value, base)`, per generics-over-copies.

Counts: critical 0, high 0, medium 3, low 3.
