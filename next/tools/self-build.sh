#!/bin/bash
# The ported compiler built by itself through LLVM:
#   next0  the lab package next/compiler, built by the lab's strata
#   next1  next/compiler-next built by next0 through the lab backend
#   next2  next/compiler-next built by next1 through LLVM, with core-next
#   next3  next/compiler-next built by next2 through LLVM
# next2.ll and next3.ll must be the same bytes: the fixed point. Then the
# examples are built and run by next2. Outputs are in next/compiler-next/.next.
# FROM=1|2|3 starts at that step, keeping what is built before it.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }
next0="$root/next/compiler/target/next0"
source="$root/next/compiler-next"
out="$source/.next"
core="$root/next/core-next"
runtime="$root/next/runtime/runtime.c"
from=${FROM:-1}
mkdir -p "$out"
cd "$root" || exit 1

if [ "$from" -le 1 ]; then
  echo "next1: next0 builds compiler-next through the lab backend"
  NEXT_CORE="$root/next/core" STRATA_JOBS=4 run 4000 900 "$next0" build "$source" -o "$out/next1" > "$out/next1.log" 2>&1 || { grep -v '^warning' "$out/next1.log" | head -30; exit 1; }
fi
if [ "$from" -le 2 ]; then
  echo "next2: next1 builds compiler-next through LLVM"
  run "${CAP:-1500}" 900 "$out/next1" build "$source" --core "$core" --backend llvm --runtime "$runtime" -o "$out/next2" > "$out/next2.log" 2>&1 || { head -30 "$out/next2.log"; exit 1; }
fi
echo "next3: next2 builds compiler-next through LLVM"
run "${CAP:-1500}" 900 "$out/next2" build "$source" --core "$core" --backend llvm --runtime "$runtime" -o "$out/next3" > "$out/next3.log" 2>&1 || { head -30 "$out/next3.log"; exit 1; }
if cmp -s "$out/next2.ll" "$out/next3.ll"; then
  echo "fixed point: next2.ll and next3.ll are the same ($(wc -c < "$out/next2.ll") bytes)"
else
  echo "no fixed point: next2.ll and next3.ll differ"
  exit 1
fi
failed=0
cd "$root/next/examples/run" || exit 1
for folder in */; do
  folder=${folder%/}
  [ -f "$folder/strata.toml" ] || continue
  mkdir -p "$folder/.next/self"
  arguments=()
  if [ -f "$folder/arguments.txt" ]; then
    while IFS= read -r line; do arguments+=("$line"); done < "$folder/arguments.txt"
  fi
  if ! "$out/next2" build "$folder" --core "$core" --backend llvm --runtime "$runtime" -o "$folder/.next/self/program" > "$folder/.next/self/build.log" 2>&1; then
    echo "FAIL $folder: next2 did not build it"
    head -10 "$folder/.next/self/build.log"
    failed=1
    continue
  fi
  (cd "$folder" && perl -e 'alarm 60; exec @ARGV' ./.next/self/program ${arguments[@]+"${arguments[@]}"}) > "$folder/.next/self/output.txt" 2>&1
  if diff -u "$folder/expected.txt" "$folder/.next/self/output.txt" > "$folder/.next/self/diff.txt"; then
    echo "ok   $folder"
  else
    echo "FAIL $folder: its output differs"
    head -20 "$folder/.next/self/diff.txt"
    failed=1
  fi
done
exit $failed
