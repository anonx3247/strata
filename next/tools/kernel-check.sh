#!/bin/bash
# Builds next/kernel-check (the compiler's modules and the kernel, with a main
# of its own) with the self-built compiler through LLVM, then runs the
# kernel's own goals, proves the laws of next/examples/laws from their text,
# and checks that none of next/examples/laws-refused is proven. NEXT is the compiler to build with (next/target/next, which tools/bootstrap.sh builds).
# SKIP_BUILD=1 keeps the program already built.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }
next=${NEXT:-$root/next/target/next}
core="$root/next/core-next"
out="$root/next/kernel-check/.next"
mkdir -p "$out"
cd "$root" || exit 1
for module in next/compiler-next/*.st; do
  name=$(basename "$module")
  [ "$name" = main.st ] || ln -sf "../compiler-next/$name" "next/kernel-check/$name"
done
if [ -z "${SKIP_BUILD:-}" ]; then
  run "${CAP:-2000}" 900 "$next" build next/kernel-check --core "$core" --backend llvm --runtime next/runtime/runtime.c -o "$out/kernel-check" > "$out/build.log" 2>&1 || { head -30 "$out/build.log"; exit 1; }
fi
failed=0
export NEXT_CORE="$core"
run 3000 300 "$out/kernel-check" goals > "$out/goals.txt" 2>&1 || failed=1
diff -u next/kernel-check/goals-expected.txt "$out/goals.txt" > "$out/goals.diff" || { echo "FAIL the kernel's goals"; head -20 "$out/goals.diff"; failed=1; }
run 3000 300 "$out/kernel-check" prove next/examples/laws > "$out/laws.txt" 2>&1 || failed=1
diff -u next/examples/laws/expected.txt "$out/laws.txt" > "$out/laws.diff" || { echo "FAIL the laws of next/examples/laws"; head -20 "$out/laws.diff"; failed=1; }
"$out/kernel-check" prove next/examples/laws-refused > "$out/refused.txt" 2>&1
diff -u next/examples/laws-refused/expected.txt "$out/refused.txt" > "$out/refused.diff" || { echo "FAIL the false laws of next/examples/laws-refused"; head -20 "$out/refused.diff"; failed=1; }
grep -q "^proven" "$out/refused.txt" && { echo "FAIL a false law was proven"; failed=1; }
[ $failed = 0 ] && echo "ok   kernel goals, next/examples/laws, next/examples/laws-refused"
exit $failed
