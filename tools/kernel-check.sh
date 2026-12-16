#!/bin/bash
# The kernel on the sample laws, through `strata verify`: every
# law of examples/laws is proven from its text, and none of
# examples/laws-refused is. NEXT is the compiler (target/strata,
# which tools/bootstrap.sh builds). The kernel's own goals run as the test
# `kernel_goals` of the compiler.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }
next=${NEXT:-$root/target/strata}
out="$root/target/kernel-check"
mkdir -p "$out"
cd "$root" || exit 1
failed=0
# `verify --assumed` names rung 1's own laws as trusted while the kernel has not proven them.
run 3000 300 "$next" verify examples/laws-refused --core core --assumed --rung static > "$out/assumed.txt" 2>&1
[ "$(grep -c "a law of rung 1, trusted" "$out/assumed.txt")" = 6 ] || { echo "FAIL verify --assumed does not list rung 1's six unproven laws"; tail -3 "$out/assumed.txt"; failed=1; }
run 3000 300 "$next" verify examples/laws --core core > "$out/laws.txt" 2>&1
if grep ", law: " "$out/laws.txt" | grep -v ", law: proven"; then
  echo "FAIL a law of examples/laws is not proven"; failed=1
fi
grep -q "positive_product .*, law: proven \[z3\]" "$out/laws.txt" || { echo "FAIL a law \`by auto\` did not reach the ladder"; failed=1; }
grep -q "spread .*, assert: proven \[kernel" "$out/laws.txt" || { echo "FAIL an \`assert … by\` was not proven by the kernel"; failed=1; }
grep -q "doubled_at_least .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a law by induction over an integer is not proven by the kernel"; failed=1; }
grep -q "sum_to_at_least .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a function that calls itself at an integer is not read by the kernel"; failed=1; }
grep -q "all_reversals_within .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a cited law's condition is not met from the hypotheses, or its inequalities do not close a Bool comparison"; failed=1; }
grep -q "cube_above .*, law: proven \[kernel\] on the word of the ladder's proof of law" "$out/laws.txt" || { echo "FAIL a law the ladder proved is not cited by a kernel proof"; failed=1; }
grep -q "grown_from_at_most .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a split on a Bool does not reach the hypotheses that name it"; failed=1; }
grep -q "hops_within_fuel .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a function read with fuel has no equation"; failed=1; }
grep -q "row_cells_count .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a generic law by induction over an integer is not proven by the kernel"; failed=1; }
grep -q "appended_at .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a generic law that indexes a list of its type parameter is not proven by the kernel"; failed=1; }
grep -q "products_natural .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL arithmetic does not know a product of non-negatives is non-negative"; failed=1; }
grep -q "counter_step_default .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a record literal's left-out field is not read as its default"; failed=1; }
grep -q "exchanged_difference_flips .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a call does not give its \`mut\` arguments their new values"; failed=1; }
grep -q "bumped_in_loop_four .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a call with a \`mut\` argument in a loop is not read"; failed=1; }
grep -q "taken_twice_inside_doubles .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a call with a \`mut\` argument inside an expression is not read"; failed=1; }
grep -q "places_count_natural .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL functions that call each other are not read by the kernel"; failed=1; }
grep -q "diagonal .*, invariant on entry: proven \[kernel" "$out/laws.txt" || { echo "FAIL a loop invariant the solver does not read is not proven on entry by the kernel"; failed=1; }
grep -q "diagonal .*, invariant after a pass: proven \[kernel" "$out/laws.txt" || { echo "FAIL a loop invariant the solver does not read is not proven kept by a pass by the kernel"; failed=1; }
grep -q "taken_in_arm_sums .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a call with a \`mut\` argument inside a branch is not read"; failed=1; }
grep -q "ignored_arguments_agree .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL two calls of one function at different arguments are not equal by unfolding"; failed=1; }
grep -q "right_side_holds .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a disjunction with one side refuted does not give the other"; failed=1; }
grep -q "inserted_keeps_positive .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL the entries an insert keeps are not known to hold what every entry held"; failed=1; }
grep -q "found_value_positive .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a value found in a dict is not known to hold what every entry holds"; failed=1; }
grep -q "first_size_nonzero .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a list element is not known to meet its type's field refinements"; failed=1; }
grep -q "put_keeps_others .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a list with one item put in is not known to keep its count and other places"; failed=1; }
grep -q "negated_order_is_above .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a negated order of integers is not read by arithmetic"; failed=1; }
grep -q "converted_back .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a conversion from Int to a machine integer is not read"; failed=1; }
grep -q ", law: proven \[kernel" "$out/laws.txt" || { echo "FAIL no law of examples/laws was read"; tail -5 "$out/laws.txt"; failed=1; }
run 3000 300 "$next" verify examples/laws-refused --core core > "$out/refused.txt" 2>&1
if grep ", law: proven" "$out/refused.txt" | grep -v "^main\.sized_nonzero \|^main\.reversal_within "; then
  echo "FAIL a false law was proven"; failed=1
fi
if grep ", assert: proven" "$out/refused.txt"; then
  echo "FAIL a false assert was proven"; failed=1
fi
if grep ", invariant .*: proven \[kernel" "$out/refused.txt"; then
  echo "FAIL a false loop invariant was proven by the kernel"; failed=1
fi
grep -q ", law: " "$out/refused.txt" || { echo "FAIL no law of examples/laws-refused was read"; tail -5 "$out/refused.txt"; failed=1; }
# A kept verdict stands only while what the kernel read is unchanged: the
# laws of examples/laws-kept are proven and kept; then a function and an
# impl's method change so that three laws are false, and none of the three may
# be shown as proven again; and `ping` stops calling `pong`, so the law that
# reads it through `doubled` is not kept as unknown.
kept="$out/kept"
rm -rf "$kept"; mkdir -p "$kept"
cp "$root/examples/laws-kept/main.strata" "$root/examples/laws-kept/strata.toml" "$kept/"
run 3000 300 "$next" verify "$kept" --core core > "$out/kept-first.txt" 2>&1
[ "$(grep -c ", law: proven \[kernel" "$out/kept-first.txt")" = 4 ] || { echo "FAIL the laws of examples/laws-kept are not proven at first"; tail -5 "$out/kept-first.txt"; failed=1; }
run 3000 300 "$next" verify "$kept" --core core > "$out/kept-again.txt" 2>&1
[ "$(grep -c ", law: proven \[kernel\] (kept)" "$out/kept-again.txt")" = 4 ] || { echo "FAIL unchanged laws are not kept"; tail -5 "$out/kept-again.txt"; failed=1; }
sed -i.bak -e 's/\[head\] + rebuilt(items: rest)/[head + 1] + rebuilt(items: rest)/' -e 's/Shelf { items: self.items }/Shelf { items: [] }/' -e 's/pong(steps: steps - 1)/0/' "$kept/main.strata"
run 3000 300 "$next" verify "$kept" --core core > "$out/kept-changed.txt" 2>&1
if grep -E "(rebuilt_is_same|rebuilt_twice|shelves_copied) .*, law: proven" "$out/kept-changed.txt"; then
  echo "FAIL a kept verdict outlived the code its proof read"; failed=1
fi
grep -q "all_copied_is_same .*, law: proven \[kernel\] (kept)" "$out/kept-changed.txt" || { echo "FAIL a law whose proof read nothing that changed was not kept"; failed=1; }
grep -q "doubled_is_sum .*, law: proven \[kernel\] (not asked)" "$out/kept-changed.txt" || { echo "FAIL a law kept as unknown outlived a function its proof tried to read"; grep doubled_is_sum "$out/kept-changed.txt"; failed=1; }
# A law over a generic type, proven by the kernel, is written to the proof
# cache and kept on the next run.
mirror="$out/mirror"
rm -rf "$mirror"; mkdir -p "$mirror"
cp "$root/examples/laws-mirror/main.strata" "$root/examples/laws-mirror/strata.toml" "$mirror/"
run 3000 300 "$next" verify "$mirror" --core core > "$out/mirror-first.txt" 2>&1 || { echo "FAIL verify of examples/laws-mirror ended badly"; tail -5 "$out/mirror-first.txt"; failed=1; }
run 3000 300 "$next" verify "$mirror" --core core > "$out/mirror-again.txt" 2>&1
grep -q "mirror_twice .*, law: proven \[kernel\] (kept)" "$out/mirror-again.txt" || { echo "FAIL the kernel's verdict on mirror_twice is not kept"; tail -5 "$out/mirror-again.txt"; failed=1; }
[ $failed = 0 ] && echo "ok   examples/laws proven, examples/laws-refused not"
exit $failed
