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
grep -q ", law: proven \[kernel" "$out/laws.txt" || { echo "FAIL no law of next/examples/laws was read"; tail -5 "$out/laws.txt"; failed=1; }
run 3000 300 "$next" verify next/examples/laws-refused --core next/core > "$out/refused.txt" 2>&1
if grep ", law: proven" "$out/refused.txt"; then
  echo "FAIL a false law was proven"; failed=1
fi
grep -q ", law: " "$out/refused.txt" || { echo "FAIL no law of next/examples/laws-refused was read"; tail -5 "$out/refused.txt"; failed=1; }
[ $failed = 0 ] && echo "ok   next/examples/laws proven, next/examples/laws-refused not"
exit $failed
