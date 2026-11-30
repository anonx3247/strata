#!/bin/bash
# The backend built by itself through LLVM, twice: the trial built through the
# lab backend builds its own source (trial2), trial2 builds it again (trial3),
# and the two LLVM texts must be the same bytes. Then the examples are built
# by trial2 and by the lab-built trial, and their LLVM texts compared.
# Run next/tools/run-backend-trial.sh first: it builds `next` and the trial.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }
next="$root/next/compiler/target/next0"
out="$root/next/backend-trial/.next"
runtime="$root/next/runtime/runtime.c"

"$next" dump "$root/next/backend-trial" --core "$root/next/core-next" -o "$out/self.stored" || exit 1
run 4000 600 "$out/trial" "$out/self.stored" "$out/trial2" "$runtime" || { echo "the trial did not build itself"; exit 1; }
run 4000 600 "$out/trial2" "$out/self.stored" "$out/trial3" "$runtime" || { echo "trial2 did not build the trial"; exit 1; }
if cmp -s "$out/trial2.ll" "$out/trial3.ll"; then
  echo "fixed point: trial2.ll and trial3.ll are the same ($(wc -c < "$out/trial2.ll") bytes)"
else
  echo "no fixed point: trial2.ll and trial3.ll differ"
  exit 1
fi
failed=0
for folder in "$root"/next/examples/run/*/; do
  name=$(basename "$folder")
  [ -f "$folder/.next/llvm/stored.txt" ] || continue
  "$out/trial2" "$folder/.next/llvm/stored.txt" "$out/example2" "$runtime" > /dev/null 2>&1
  if cmp -s "$out/example2.ll" "$folder/.next/llvm/program.ll"; then
    echo "ok   $name: the same LLVM text from both"
  else
    echo "FAIL $name: trial2's LLVM text differs"
    failed=1
  fi
done
exit $failed
