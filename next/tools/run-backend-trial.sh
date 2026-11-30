#!/bin/bash
# Runs next/examples/run (or the examples named) through the LLVM backend and
# the real core (next/core-next), and compares each program's output with its
# expected.txt. Until the front end runs in the new language, the stored
# packages come from the lab-built `next dump`, and the backend runs as the
# program next/backend-trial, built through the lab backend.
# SKIP_BUILD=1 keeps the `next` and the trial already built.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }

next="$root/next/compiler/target/next0"
trial="$root/next/backend-trial/.next/trial"
if [ -z "${SKIP_BUILD:-}" ]; then
  cd "$root/next/compiler" || exit 1
  mkdir -p target
  if ! STRATA_JOBS=4 run 4000 600 strata build --no-verify -o target/next0 > target/next0.log 2>&1; then
    grep -v '^warning' target/next0.log | tail -40
    echo "next did not build"
    exit 1
  fi
  python3 "$root/next/tools/make_tree_reader.py" || exit 1
  python3 "$root/next/tools/make_trial_walk.py" || exit 1
  mkdir -p "$root/next/backend-trial/.next"
  if ! NEXT_CORE="$root/next/core" STRATA_JOBS=4 run 4000 600 "$next" build "$root/next/backend-trial" -o "$trial" > "$root/next/backend-trial/.next/build.log" 2>&1; then
    grep -v '^warning' "$root/next/backend-trial/.next/build.log" | head -40
    echo "the backend trial did not build"
    exit 1
  fi
fi

failed=0
cd "$root/next/examples/run" || exit 1
for folder in ${@:-*}; do
  folder=${folder%/}
  [ -f "$folder/strata.toml" ] || continue
  out="$folder/.next/llvm"
  mkdir -p "$out"
  arguments=()
  if [ -f "$folder/arguments.txt" ]; then
    while IFS= read -r line; do arguments+=("$line"); done < "$folder/arguments.txt"
  fi
  if ! "$next" dump "$folder" --core "$root/next/core-next" -o "$out/stored.txt" > "$out/build.log" 2>&1 \
    || ! "$trial" "$out/stored.txt" "$out/program.ll" >> "$out/build.log" 2>&1 \
    || ! clang -O1 -Wno-override-module -o "$out/program" "$out/program.ll" "$root/next/runtime/runtime.c" >> "$out/build.log" 2>&1; then
    echo "FAIL $folder: it did not build"
    head -20 "$out/build.log"
    failed=1
    continue
  fi
  (cd "$folder" && perl -e 'alarm 60; exec @ARGV' ./.next/llvm/program ${arguments[@]+"${arguments[@]}"}) > "$out/output.txt" 2>&1
  if diff -u "$folder/expected.txt" "$out/output.txt" > "$out/diff.txt"; then
    echo "ok   $folder"
  else
    echo "FAIL $folder: its output differs"
    head -30 "$out/diff.txt"
    failed=1
  fi
done
exit $failed
