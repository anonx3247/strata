# Audit: compiler-next/syntax and compiler-next/parse

Read-only audit of the worktree at /Users/neosapien/dev/strata-audit/next. Nothing was run. Every scenario below comes from reading the code by hand.
Note: `syntax/number.strata` is node numbering (SPEC 3.1), not number literals. Literals live in `syntax/lex.strata`.

## HIGH

### H1. The keyword set differs from SPEC 1.3. CONFIRMED.
`syntax/lex.strata:703-777` (`keywords()`), and the test at `lex.strata:~1540` (`keywords().len() == 73`).
- Missing from the list: `example`, `prints`, `global`, `defer`. The spec has all four as reserved.
- In the list but not in the spec: `trait`, `integration`, `comptime`. SPEC 7.x says there is no `comptime` keyword (user, 2026-12-06).
- What goes wrong:
  - `defer := 1` and `global := 2` are accepted as variable names, which the spec refuses.
  - `fn trait()` and `x.comptime` are refused, which the spec accepts.
  - `defer f()` lexes as two identifiers, and `parse_block` then fails with "expected the end of the statement".
- Fix: make the list exactly SPEC 1.3's 74 keywords. Remove the `comptime` forms (`parse/expressions.strata:788, 954, 1808, 2479`) and `integration test` (`parse/module.strata:304`). Turn the `trait` message into an ordinary "unexpected identifier" error.

### H2. The parser has no `defer`, `global` or `example`. CONFIRMED (divergence).
- `parse/expressions.strata:2467` (`parse_statement_form`) has no `defer` branch. SPEC 2.8 has `"defer" expression`.
- `parse/module.strata:275` (`parse_definition_form`) has no `global` and no `example`. SPEC 2.3 has `global [mut] x: T [= e]` and `example [for path:] [with(...)] e => [prints] e`.
- Failing input: `global mut score: u64 = 0` gives "expected a definition (...)".
- Fix: add the forms. If they are meant for later ("built late"), say so in REBUILD.md and reserve the keywords now (see H1).

## MEDIUM

### M1. `where e` is not a primary expression. CONFIRMED (divergence).
`parse/expressions.strata:751-833` (`parse_keyword_form`), and `starts_expression` at `:933` leaves out `where`.
- SPEC 2.5 has `primary = ... | "where" expression` at level 1.
- `where` is only read after a type (`:1676`), in match arms and in comprehensions.
- Failing input: `x := where it > 0` gives "expected an expression".
- Fix: add a `where` branch that parses a whole expression, and add `where` to `starts_expression`.

### M2. `arena (…) size n { … }` is refused. CONFIRMED (divergence).
`parse/expressions.strata:797-801, 835-854`.
- The grammar has `"arena" "(" ids ")" [ "size" postfix ] block`.
- After the inputs, `parse_block` expects `{` and finds `size`, so it errors.
- Fix: after the inputs, if `size` comes next (an identifier, since it is no keyword), read a postfix expression and store it.

### M3. Compound assignment copies the place, so the place is evaluated twice. PLAUSIBLE.
`syntax/sugar.strata:934-956` (`compound_assignment`).
- `xs[next()] += 1` becomes `WrittenAssign { place: xs[next()], value: Add(xs[next()], 1) }`, so the tree holds `next()` twice.
- SPEC 2.8: "`a op= b` is `a = a op b` ... with the place `a` evaluated once."
- It is only PLAUSIBLE because a later layer (elaborate or lowering) might bind the index parts first. I found nothing in syntax/ or parse/ that does.
- Fix: bind the non-name index and base subexpressions to binders first, as `comparison_chain` does for middle operands, or document which layer does it.

### M4. A comparison chain evaluates its middle operand before its left one. CONFIRMED (follows the spec's own wording, but conflicts with left-to-right order).
`syntax/sugar.strata:270-332`.
- `f() < g() < h()` becomes `{ 0middle1 := g(); f() < 0middle1 && 0middle1 < h() }`, so `g` runs before `f`.
- SPEC 2.5 says "with the middle operand bound first", while SPEC 7.1 says evaluation is left to right.
- Fix (spec decision): also bind every earlier non-trivial operand in order, or bind each middle operand lazily inside the `&&` chain.

## LOW

### L1. A tuple index after `.` takes hex, binary and `_` forms. CONFIRMED.
`syntax/lex.strata:868-888` (`read_number` with `integer_only`), and `parse/expressions.strata:1342` (`element_index`).
- Inputs: `pair.0x1`, `pair.0b1` and `t.1_0` read as elements 1, 1 and 10.
- SPEC 1.5 says after `.` a number is read "as an integer only", and the grammar is `"." digits`.
- Fix: with `integer_only`, read decimal digits only, with no `_`. Or have `element_index` refuse the other forms.

### L2. Match arms may be separated by a newline with no comma. CONFIRMED (divergence).
`parse/expressions.strata:921-926`.
- The grammar is `"{" { arm "," } "}"`, but `match x {\n A => 1\n B => 2\n}` is accepted.
- Fix: require `,` unless the next token is `}`, or write the newline form into the spec.

### L3. `frozen { … }` with no list is accepted. CONFIRMED (divergence).
`parse/expressions.strata:802-812`.
- The grammar requires `"frozen" "(" ids ")" block`. The code also accepts `{` directly, and then gets no inputs.
- Fix: require `(`.

### L4. `x or name { … }` is read as a record literal of type `name`. CONFIRMED.
`parse/expressions.strata:1386, 1460-1466`.
- The binder form is checked only for `except` (`catches && binder_ahead`). After `or`, a lowercase name then `{` goes to `parse_tight`, which builds `WrittenRecord { named: name }`, because `names_a_type` accepts any name.
- SPEC 2.9 says a lowercase identifier before `{` after `except`/`or` is the binding form.
- Fix: after `or`, give a clear error for the binding form ("`or` has nothing to bind"). Also have `names_a_type` require a capitalised last segment, which matches SPEC 5.6.

### L5. `space_before` of the first token in an interpolation is false. PLAUSIBLE.
`syntax/lex.strata:166` (`mut space := opening < 0`).
- SPEC 1.2: `space_before` is true "when it is the first token". The code and its test (`an_f_string_is_...`) make it false inside an interpolation.
- Fix: settle this in the spec (first token of the text, or of each token list), then align.

### L6. A conflict marker on the first line after a BOM is not recognised. CONFIRMED (edge case).
`syntax/lex.strata:543`.
- The check `position > 0 && !byte_is(position - 1, LF)` fails at position 3 after a BOM, so `\u{feff}<<<<<<< ours` lexes as `<<` punctuation.
- Fix: treat `position == start of text after the BOM` as the start of a line.

### L7. Seven-digit `\u{…}` is reported as "unknown escape" when it is not closed. CONFIRMED (message only).
`syntax/lex.strata:367-385`.
- `"\u{12345678}"` stops reading at 7 digits, sees no `}`, and reports "an unknown escape" instead of "out of range".
- Fix: read every hex digit, then check the count.

### L8. Repo rules (CLAUDE.md).
- **Example tests where laws belong:**
  - `syntax/lex.strata:1373-1750`: about 10 `test` blocks of `kinds_of(...) == [...]` examples. Number values, string escapes and layout are properties to state as laws, as SPEC 1.11 sketches: `numbers_round_trip`, `strings_round_trip`.
  - `parse/tests.strata` (611 lines) is the same.
  - `layout_drops_only_newlines` is stated with `?proof_...` and never proven, which is allowed at L3+.
- **A comment stating a fact about the code:** `parse/module.strata:142`, `// the module reads as ours: theirs and the base are read and left out`. Make it a doc on a named function, for example `skip_conflict_sides`.
- **Abbreviations:** `p` is the name of the Parser parameter all through parse/ (`parse_binary(mut p ...)`, `parse_postfix(mut p ...)`), mixed with `_p`. Use `parser`.
- **Near-identical code that should be one generic:**
  - `parse_tight` (`expressions.strata:1443`) repeats the call/index/member/record loop of `parse_postfix` (`:459`). Factor out a shared `parse_links(with_handlers: Bool)`.
  - `first_item` and `statement_operator` (`cursor.strata:459, 498`) are the same depth scan with different predicates.
  - `parse_block` and `parse_conflict_side` (`expressions.strata:2359, 2407`) are near copies.
- **Dead branch:** in `parse_keyword_form`, the `true`/`false` branch (`:770`) can never run, because `parse_primary` handles literals first.

## Checked and found correct
- Operator precedence and associativity against the 17 levels of SPEC 2.5:
  - `**` is right-associative and takes a prefix operand on its right, so `-x ** 2` is `-(x ** 2)`.
  - Non-chaining comparisons and the `!=`/`is` refusals are right.
  - `==>` groups to the right and `<=>` does not associate.
- Handlers bind tight.
- The head rule for `{`.
- Number literals:
  - leading zeros, placement of `_`, `1.`, `.5` and `1..n`;
  - the exponent limit;
  - normalising trailing zeros;
  - `Small`/`Large` split at 2^64 (Int is unbounded).
- UTF-8 decoding: overlongs, surrogates and the range above U+10FFFF.
- CR rules, BOM rules and control characters in strings.
- f-strings: `{{`, empty and unclosed interpolations, comments inside them, and nested strings.
- Layout rules 1-3, the `derive ... for` rule, and newlines before comments, together with `start`'s `only_before_comments`.
- Every loop advances on each pass or exits, so no case of non-termination was found.
- The node order and parent indices in `syntax/number.strata` are consistent between `collect` and `place_under`.
