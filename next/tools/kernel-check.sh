#!/bin/bash
# The kernel on the sample laws, through `next verify`: every
# law of next/examples/laws is proven from its text, and none of
# next/examples/laws-refused is. NEXT is the compiler (next/target/next,
# which tools/bootstrap.sh builds). The kernel's own goals run as the test
# `kernel_goals` of the compiler.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }
next=${NEXT:-$root/next/target/next}
out="$root/next/target/kernel-check"
mkdir -p "$out"
cd "$root" || exit 1
failed=0
# `verify --assumed` names rung 1's own laws as trusted while the kernel has not proven them.
run 3000 300 "$next" verify next/examples/laws-refused --core next/core --assumed --rung static > "$out/assumed.txt" 2>&1
[ "$(grep -c "a law of rung 1, trusted" "$out/assumed.txt")" = 9 ] || { echo "FAIL verify --assumed does not list rung 1's nine laws"; tail -3 "$out/assumed.txt"; failed=1; }
run 3000 300 "$next" verify next/examples/laws --core next/core > "$out/laws.txt" 2>&1
if grep ", law: " "$out/laws.txt" | grep -v ", law: proven"; then
  echo "FAIL a law of next/examples/laws is not proven"; failed=1
fi
grep -q "positive_product .*, law: proven \[z3\]" "$out/laws.txt" || { echo "FAIL a law \`by auto\` did not reach the ladder"; failed=1; }
grep -q "spread .*, assert: proven \[kernel" "$out/laws.txt" || { echo "FAIL an \`assert … by\` was not proven by the kernel"; failed=1; }
grep -q "doubled_at_least .*, law: proven \[kernel" "$out/laws.txt" || { echo "FAIL a law by induction over an integer is not proven by the kernel"; failed=1; }
grep -q ", law: proven \[kernel" "$out/laws.txt" || { echo "FAIL no law of next/examples/laws was read"; tail -5 "$out/laws.txt"; failed=1; }
run 3000 300 "$next" verify next/examples/laws-refused --core next/core > "$out/refused.txt" 2>&1
if grep ", law: proven" "$out/refused.txt"; then
  echo "FAIL a false law was proven"; failed=1
fi
if grep ", assert: proven" "$out/refused.txt"; then
  echo "FAIL a false assert was proven"; failed=1
fi
grep -q ", law: " "$out/refused.txt" || { echo "FAIL no law of next/examples/laws-refused was read"; tail -5 "$out/refused.txt"; failed=1; }
# A kept verdict stands only while what the kernel read is unchanged: the
# laws of next/examples/laws-kept are proven and kept; then a function and an
# impl's method change so that three laws are false, and none of the three may
# be shown as proven again.
kept="$out/kept"
rm -rf "$kept"; mkdir -p "$kept"
cp "$root/next/examples/laws-kept/main.strata" "$root/next/examples/laws-kept/strata.toml" "$kept/"
run 3000 300 "$next" verify "$kept" --core next/core > "$out/kept-first.txt" 2>&1
[ "$(grep -c ", law: proven \[kernel" "$out/kept-first.txt")" = 4 ] || { echo "FAIL the laws of next/examples/laws-kept are not proven at first"; tail -5 "$out/kept-first.txt"; failed=1; }
run 3000 300 "$next" verify "$kept" --core next/core > "$out/kept-again.txt" 2>&1
[ "$(grep -c ", law: proven \[kernel\] (kept)" "$out/kept-again.txt")" = 4 ] || { echo "FAIL unchanged laws are not kept"; tail -5 "$out/kept-again.txt"; failed=1; }
sed -i.bak -e 's/\[head\] + rebuilt(items: rest)/[head + 1] + rebuilt(items: rest)/' -e 's/Shelf { items: self.items }/Shelf { items: [] }/' "$kept/main.strata"
run 3000 300 "$next" verify "$kept" --core next/core > "$out/kept-changed.txt" 2>&1
if grep -E "(rebuilt_is_same|rebuilt_twice|shelves_copied) .*, law: proven" "$out/kept-changed.txt"; then
  echo "FAIL a kept verdict outlived the code its proof read"; failed=1
fi
grep -q "all_copied_is_same .*, law: proven \[kernel\] (kept)" "$out/kept-changed.txt" || { echo "FAIL a law whose proof read nothing that changed was not kept"; failed=1; }
[ $failed = 0 ] && echo "ok   next/examples/laws proven, next/examples/laws-refused not"
exit $failed
