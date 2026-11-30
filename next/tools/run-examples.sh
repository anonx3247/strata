#!/bin/bash
# Builds `next` once (next/compiler/target/next0; or takes the one NEXT names), then builds and runs each
# program of next/examples/run (or those named), and compares what it prints
# with its expected.txt. A program's arguments are the lines of its
# arguments.txt, its exit code is its exit-code.txt when it has one, and what
# `next test` prints for it is its expected-tests.txt. GUARD is the memory guard heavy commands run under, when
# there is one.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
guard=${GUARD:-$root/.claude/guard.sh}
[ -x "$guard" ] || guard=/Users/neosapien/dev/strata/.claude/guard.sh
run() { if [ -x "$guard" ]; then "$guard" "$@"; else shift 2; "$@"; fi; }

next=${NEXT:-}
if [ -z "$next" ]; then
  cd "$root/next/compiler" || exit 1
  mkdir -p target
  if ! STRATA_JOBS=4 run 4000 600 strata build --no-verify -o target/next0 > target/next0.log 2>&1; then
    grep -v '^warning' target/next0.log | tail -40
    echo "next did not build"
    exit 1
  fi
  next="$root/next/compiler/target/next0"
fi
export NEXT_CORE="$root/next/core"
export NEXT_STD="$root/next/std"

failed=0
cd "$root/next/examples/run" || exit 1
for folder in ${@:-*}; do
  folder=${folder%/}
  [ -f "$folder/strata.toml" ] || continue
  arguments=()
  if [ -f "$folder/arguments.txt" ]; then
    while IFS= read -r line; do arguments+=("$line"); done < "$folder/arguments.txt"
  fi
  mkdir -p "$folder/.next"
  if ! STRATA_JOBS=4 run 4000 600 "$next" build "$folder" -o "$folder/.next/program" > "$folder/.next/build.log" 2>&1; then
    echo "FAIL $folder: it did not build"
    head -30 "$folder/.next/build.log"
    failed=1
    continue
  fi
  (cd "$folder" && perl -e 'alarm 60; exec @ARGV' ./.next/program ${arguments[@]+"${arguments[@]}"}) > "$folder/.next/output.txt" 2>&1
  code=$?
  if ! diff -u "$folder/expected.txt" "$folder/.next/output.txt" > "$folder/.next/diff.txt"; then
    echo "FAIL $folder: its output differs"
    head -30 "$folder/.next/diff.txt"
    failed=1
  elif [ -f "$folder/exit-code.txt" ] && [ "$code" != "$(cat "$folder/exit-code.txt")" ]; then
    echo "FAIL $folder: it exits with $code, not $(cat "$folder/exit-code.txt")"
    failed=1
  else
    echo "ok   $folder"
  fi
  if [ -f "$folder/expected-tests.txt" ]; then
    STRATA_JOBS=4 run 4000 600 "$next" test "$folder" > "$folder/.next/tests.txt" 2>&1
    echo "exit $?" >> "$folder/.next/tests.txt"
    if diff -u "$folder/expected-tests.txt" "$folder/.next/tests.txt" > "$folder/.next/tests-diff.txt"; then
      echo "ok   $folder (tests)"
    else
      echo "FAIL $folder: its tests' output differs"
      head -30 "$folder/.next/tests-diff.txt"
      failed=1
    fi
  fi
done
exit $failed
